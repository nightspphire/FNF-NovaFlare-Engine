package scripts.lua;

import Type.ValueType;

import openfl.display.BlendMode;

import substates.GameOverSubstate;

import games.backend.WeekData;
import games.objects.Character;

typedef LuaTweenOptions =
{
	type:FlxTweenType,
	startDelay:Float,
	onUpdate:Null<String>,
	onStart:Null<String>,
	onComplete:Null<String>,
	loopDelay:Float,
	ease:EaseFunction
}

class LuaUtils
{
	public static final Function_Stop:Dynamic = "##PSYCHLUA_FUNCTIONSTOP";
	public static final Function_Continue:Dynamic = "##PSYCHLUA_FUNCTIONCONTINUE";
	public static final Function_StopLua:Dynamic = "##PSYCHLUA_FUNCTIONSTOPLUA";
	public static final Function_StopHScript:Dynamic = "##PSYCHLUA_FUNCTIONSTOPHSCRIPT";
	public static final Function_StopAll:Dynamic = "##PSYCHLUA_FUNCTIONSTOPALL";

	public static function getLuaTween(options:Dynamic)
	{
		return {
			type: getTweenTypeByString(options.type),
			startDelay: options.startDelay,
			onUpdate: options.onUpdate,
			onStart: options.onStart,
			onComplete: options.onComplete,
			loopDelay: options.loopDelay,
			ease: getTweenEaseByString(options.ease)
		};
	}

	public static function parseFloatSafe(value:Dynamic, fallback:Float = 0):Float
	{
		if (value == null)
			return fallback;
		if (Std.isOfType(value, String))
		{
			var parsed:Null<Float> = Std.parseFloat(StringTools.trim(cast value));
			return parsed != null && !Math.isNaN(parsed) ? parsed : fallback;
		}
		if (Std.isOfType(value, Bool))
			return cast(value, Bool) ? 1 : 0;
		if (Std.isOfType(value, Int))
			return cast(value, Int);
		if (Std.isOfType(value, Float))
			return cast value;
		return fallback;
	}

	public static function coercePropertyValue(instance:Dynamic, variable:String, value:Dynamic):Dynamic
	{
		if (instance == null || variable == null || !Std.isOfType(value, String))
			return value;
		var current:Dynamic = null;
		try
		{
			current = Reflect.getProperty(instance, variable);
		}
		catch (e:Dynamic)
		{
			return value;
		}
		if (current == null)
			return value;
		switch (Type.typeof(current))
		{
			case TFloat:
				var parsed:Null<Float> = Std.parseFloat(StringTools.trim(cast value));
				return parsed != null && !Math.isNaN(parsed) ? parsed : value;
			case TInt:
				var text:String = StringTools.trim(cast value);
				var parsedInt:Null<Int> = Std.parseInt(text);
				if (parsedInt != null)
					return parsedInt;
				var parsedFloat:Null<Float> = Std.parseFloat(text);
				return parsedFloat != null && !Math.isNaN(parsedFloat) ? Std.int(parsedFloat) : value;
			case TBool:
				var text:String = StringTools.trim(cast value).toLowerCase();
				if (text == 'true' || text == 'false')
					return text == 'true';
				return value;
			default:
				return value;
		}
	}

	public static function setVarInArray(instance:Dynamic, variable:String, value:Dynamic, allowMaps:Bool = false):Any
	{
		if (variable == null)
			return null;

		var playState = PlayState.instance;
		if (variable.indexOf('[') >= 0)
			return setPathInArray(instance, parsePathTokens(variable), value, playState, allowMaps);

		if (instance != null && allowMaps && isMap(instance))
		{
			// trace(instance);
			instance.set(variable, value);
			return value;
		}

		if (playState != null && playState.variables != null && playState.variables.exists(variable))
		{
			playState.variables.set(variable, value);
			return value;
		}
		if (instance == null)
			return null;
		Reflect.setProperty(instance, variable, coercePropertyValue(instance, variable, value));
		return value;
	}

	public static function getVarInArray(instance:Dynamic, variable:String, allowMaps:Bool = false):Any
	{
		if (variable == null)
			return null;

		var playState = PlayState.instance;
		if (variable.indexOf('[') >= 0)
			return getPathFromArray(instance, parsePathTokens(variable), playState, allowMaps);

		if (instance != null && allowMaps && isMap(instance))
		{
			// trace(instance);
			return instance.get(variable);
		}

		if (playState != null && playState.variables != null && playState.variables.exists(variable))
		{
			var retVal:Dynamic = playState.variables.get(variable);
			if (retVal != null)
				return retVal;
		}
		if (instance == null)
			return null;
		return Reflect.getProperty(instance, variable);
	}

	static function parsePathTokens(variable:String):Array<Dynamic>
	{
		var tokens:Array<Dynamic> = [];
		var i:Int = 0;
		var length:Int = variable.length;
		while (i < length)
		{
			var c:String = variable.charAt(i);
			if (c == '.')
			{
				i++;
				continue;
			}
			if (c == '[')
			{
				var close:Int = variable.indexOf(']', i + 1);
				if (close < 0)
					break;
				var indexToken:Array<Dynamic> = [true, variable.substring(i + 1, close)];
				tokens.push(indexToken);
				i = close + 1;
				continue;
			}
			var start:Int = i;
			while (i < length)
			{
				var ch:String = variable.charAt(i);
				if (ch == '.' || ch == '[' || ch == ']')
					break;
				i++;
			}
			if (i > start)
			{
				var propertyToken:Array<Dynamic> = [false, variable.substring(start, i)];
				tokens.push(propertyToken);
			}
			else
				i++;
		}
		return tokens;
	}

	static function readPathToken(target:Dynamic, token:Array<Dynamic>, allowMaps:Bool):Dynamic
	{
		if (target == null)
			return null;
		var isIndex:Bool = token[0];
		var key:String = token[1];
		if (isIndex)
		{
			var index:Null<Int> = Std.parseInt(key);
			if (Std.isOfType(target, FlxTypedGroup))
			{
				if (index == null)
					return null;
				var members:Array<Dynamic> = Reflect.getProperty(target, 'members');
				return members[index];
			}
			if (index != null)
				return target[index];
			return Reflect.getProperty(target, key);
		}
		if (allowMaps && isMap(target))
			return target.get(key);
		return Reflect.getProperty(target, key);
	}

	static function writePathToken(target:Dynamic, token:Array<Dynamic>, value:Dynamic, allowMaps:Bool):Void
	{
		if (target == null)
			return;
		var isIndex:Bool = token[0];
		var key:String = token[1];
		if (isIndex)
		{
			var index:Null<Int> = Std.parseInt(key);
			if (Std.isOfType(target, FlxTypedGroup))
			{
				if (index == null)
					return;
				var members:Array<Dynamic> = Reflect.getProperty(target, 'members');
				members[index] = value;
				return;
			}
			if (index != null)
				target[index] = value;
			else
				Reflect.setProperty(target, key, value);
			return;
		}
		if (allowMaps && isMap(target))
			target.set(key, value);
		else
			Reflect.setProperty(target, key, value);
	}

	static function getPathFromArray(instance:Dynamic, tokens:Array<Dynamic>, playState:PlayState, allowMaps:Bool):Dynamic
	{
		if (tokens.length == 0)
			return null;
		var target:Dynamic = null;
		var first:Array<Dynamic> = tokens[0];
		if (!first[0] && playState != null && playState.variables != null && playState.variables.exists(first[1]))
			target = playState.variables.get(first[1]);
		else if (!first[0] && instance != null)
			target = Reflect.getProperty(instance, first[1]);
		else
			target = instance;

		var start:Int = first[0] ? 0 : 1;
		if (!first[0] && target == null)
			return null;
		for (i in start...tokens.length)
		{
			if (target == null)
				return null;
			target = readPathToken(target, tokens[i], allowMaps);
		}
		return target;
	}

	static function setPathInArray(instance:Dynamic, tokens:Array<Dynamic>, value:Dynamic, playState:PlayState, allowMaps:Bool):Dynamic
	{
		if (tokens.length == 0)
			return null;
		var first:Array<Dynamic> = tokens[0];
		if (!first[0] && tokens.length == 1)
			return setVarInArray(instance, first[1], value, allowMaps);

		var target:Dynamic = null;
		if (!first[0] && playState != null && playState.variables != null && playState.variables.exists(first[1]))
			target = playState.variables.get(first[1]);
		else if (!first[0] && instance != null)
			target = Reflect.getProperty(instance, first[1]);
		else
			target = instance;

		var start:Int = first[0] ? 0 : 1;
		for (i in start...tokens.length - 1)
		{
			if (target == null)
				return null;
			target = readPathToken(target, tokens[i], allowMaps);
		}
		if (target == null)
			return null;
		writePathToken(target, tokens[tokens.length - 1], value, allowMaps);
		return value;
	}

	public static function getModSetting(saveTag:String, ?modName:String = null)
	{
		#if MODS_ALLOWED
		if (FlxG.save.data.modSettings == null)
			FlxG.save.data.modSettings = new Map<String, Dynamic>();

		var settings:Map<String, Dynamic> = FlxG.save.data.modSettings.get(modName);
		var path:String = Paths.mods('$modName/data/settings.json');
		if (FileSystem.exists(path))
		{
			if (settings == null || !settings.exists(saveTag))
			{
				if (settings == null)
					settings = new Map<String, Dynamic>();
				var data:String = File.getContent(path);
				try
				{
					// FunkinLua.luaTrace('getModSetting: Trying to find default value for "$saveTag" in Mod: "$modName"');
					var parsedJson:Dynamic = tjson.TJSON.parse(data);
					for (i in 0...parsedJson.length)
					{
						var sub:Dynamic = parsedJson[i];
						if (sub != null && sub.save != null && !settings.exists(sub.save))
						{
							if (sub.type != 'keybind' && sub.type != 'key')
							{
								if (sub.value != null)
								{
									// FunkinLua.luaTrace('getModSetting: Found unsaved value "${sub.save}" in Mod: "$modName"');
									settings.set(sub.save, sub.value);
								}
							}
							else
							{
								// FunkinLua.luaTrace('getModSetting: Found unsaved keybind "${sub.save}" in Mod: "$modName"');
								settings.set(sub.save,
									{keyboard: (sub.keyboard != null ? sub.keyboard : 'NONE'), gamepad: (sub.gamepad != null ? sub.gamepad : 'NONE')});
							}
						}
					}
					FlxG.save.data.modSettings.set(modName, settings);
				}
				catch (e:Dynamic)
				{
					var errorTitle = 'Mod name: ' + Mods.currentModDirectory;
					var errorMsg = 'An error occurred: $e';
					SUtil.showPopUp(errorMsg, errorTitle);
				}
			}
		}
		else
		{
			FlxG.save.data.modSettings.remove(modName);
			#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
			PlayState.instance.addTextToDebug('getModSetting: $path could not be found!', FlxColor.RED);
			#else
			FlxG.log.warn('getModSetting: $path could not be found!');
			#end
			return null;
		}

		if (settings.exists(saveTag))
			return settings.get(saveTag);
		#if (LUA_ALLOWED || HSCRIPT_ALLOWED)
		PlayState.instance.addTextToDebug('getModSetting: "$saveTag" could not be found inside $modName\'s settings!', FlxColor.RED);
		#else
		FlxG.log.warn('getModSetting: "$saveTag" could not be found inside $modName\'s settings!');
		#end
		#end
		return null;
	}

	public static function isMap(variable:Dynamic)
	{
		/*switch(Type.typeof(variable)){
			case ValueType.TClass(haxe.ds.StringMap) | ValueType.TClass(haxe.ds.ObjectMap) | ValueType.TClass(haxe.ds.IntMap) | ValueType.TClass(haxe.ds.EnumValueMap):
				return true;
			default:
				return false;
		}*/

		// trace(variable);
		if (variable.exists != null && variable.keyValueIterator != null)
			return true;
		return false;
	}

	public static function setGroupStuff(leArray:Dynamic, variable:String, value:Dynamic, ?allowMaps:Bool = false)
	{
		var split:Array<String> = variable.split('.');
		if (split.length > 1)
		{
			var obj:Dynamic = Reflect.getProperty(leArray, split[0]);
			for (i in 1...split.length - 1)
				obj = Reflect.getProperty(obj, split[i]);

			leArray = obj;
			variable = split[split.length - 1];
		}
		if (allowMaps && isMap(leArray))
			leArray.set(variable, value);
		else
			Reflect.setProperty(leArray, variable, coercePropertyValue(leArray, variable, value));
		return value;
	}

	public static function getGroupStuff(leArray:Dynamic, variable:String, ?allowMaps:Bool = false)
	{
		var split:Array<String> = variable.split('.');
		if (split.length > 1)
		{
			var obj:Dynamic = Reflect.getProperty(leArray, split[0]);
			for (i in 1...split.length - 1)
				obj = Reflect.getProperty(obj, split[i]);

			leArray = obj;
			variable = split[split.length - 1];
		}

		if (allowMaps && isMap(leArray))
			return leArray.get(variable);
		return Reflect.getProperty(leArray, variable);
	}

	public static function getPropertyLoop(split:Array<String>, ?checkForTextsToo:Bool = true, ?getProperty:Bool = true, ?allowMaps:Bool = false):Dynamic
	{
		var obj:Dynamic = getObjectDirectly(split[0], checkForTextsToo);
		var end = split.length;
		if (getProperty)
			end = split.length - 1;

		for (i in 1...end)
			obj = getVarInArray(obj, split[i], allowMaps);
		return obj;
	}

	public static function getObjectDirectly(objectName:String, ?checkForTextsToo:Bool = true, ?allowMaps:Bool = false):Dynamic
	{
		switch (objectName)
		{
			case 'this' | 'instance' | 'game':
				return PlayState.instance;

			default:
				var obj:Dynamic = PlayState.instance.getLuaObject(objectName, checkForTextsToo);
				if (obj == null)
					obj = getVarInArray(getTargetInstance(), objectName, allowMaps);
				return obj;
		}
	}

	inline public static function getTextObject(name:String):FlxText
	{
		if (name == null || PlayState.instance == null)
			return null;
		#if LUA_ALLOWED
		if (PlayState.instance.modchartTexts.exists(name))
			return PlayState.instance.modchartTexts.get(name);
		#end
		var obj:Dynamic = Reflect.getProperty(PlayState.instance, name);
		return Std.isOfType(obj, FlxText) ? cast obj : null;
	}

	public static function isOfTypes(value:Any, types:Array<Dynamic>)
	{
		for (type in types)
		{
			if (Std.isOfType(value, type))
				return true;
		}
		return false;
	}

	public static function isLuaSupported(value:Any):Bool
	{
		return (value == null || isOfTypes(value, [Bool, Int, Float, String, Array]) || Type.typeof(value) == ValueType.TObject);
	}

	public static inline function getTargetInstance()
	{
		var playState = PlayState.instance;
		return playState != null && playState.isDead && GameOverSubstate.instance != null ? GameOverSubstate.instance : playState;
	}

	public static inline function getLowestCharacterGroup():FlxSpriteGroup
	{
		var group:FlxSpriteGroup = PlayState.instance.gfGroup;
		var pos:Int = PlayState.instance.members.indexOf(group);

		var newPos:Int = PlayState.instance.members.indexOf(PlayState.instance.boyfriendGroup);
		if (newPos < pos)
		{
			group = PlayState.instance.boyfriendGroup;
			pos = newPos;
		}

		newPos = PlayState.instance.members.indexOf(PlayState.instance.dadGroup);
		if (newPos < pos)
		{
			group = PlayState.instance.dadGroup;
			pos = newPos;
		}
		return group;
	}

	public static function addAnimByIndices(obj:String, name:String, prefix:String, indices:Any = null, framerate:Int = 24, loop:Bool = false)
	{
		var obj:Dynamic = LuaUtils.getObjectDirectly(obj, false);
		if (obj != null && obj.animation != null)
		{
			if (indices == null)
				indices = [0];
			else if (Std.isOfType(indices, String))
			{
				var strIndices:Array<String> = cast(indices, String).trim().split(',');
				var myIndices:Array<Int> = [];
				for (i in 0...strIndices.length)
				{
					myIndices.push(Std.parseInt(strIndices[i]));
				}
				indices = myIndices;
			}

			obj.animation.addByIndices(name, prefix, indices, '', framerate, loop);
			if (obj.animation.curAnim == null)
			{
				if (obj.playAnim != null)
					obj.playAnim(name, true);
				else
					obj.animation.play(name, true);
			}
			return true;
		}
		return false;
	}

	public static function loadFrames(spr:FlxSprite, image:String, spriteType:String)
	{
		switch (spriteType.toLowerCase().trim())
		{
			// case "texture" | "textureatlas" | "tex":
			// spr.frames = AtlasFrameMaker.construct(image);

			// case "texture_noaa" | "textureatlas_noaa" | "tex_noaa":
			// spr.frames = AtlasFrameMaker.construct(image, null, true);

			case "packer" | "packeratlas" | "pac":
				spr.frames = Paths.getPackerAtlas(image);

			default:
				spr.frames = Paths.getSparrowAtlas(image);
		}
	}

	public static function resetTextTag(tag:String)
	{
		#if LUA_ALLOWED
		if (!PlayState.instance.modchartTexts.exists(tag))
			return;

		var target:FlxText = PlayState.instance.modchartTexts.get(tag);
		PlayState.instance.remove(target, true);
		target.kill();
		target.destroy();
		PlayState.instance.modchartTexts.remove(tag);
		#end
	}

	public static function checkSpriteTag(tag:FlxSprite = null, imageName:String = ''):Bool
	{
		#if LUA_ALLOWED
		if (tag == null) return true;
		if (tag.imageName != imageName) return true;

		return false;
		#end
	}

	public static function resetSpriteTag(tag:String)
	{
		#if LUA_ALLOWED
		if (!PlayState.instance.modchartSprites.exists(tag))
		{
			return;
		}

		var target:FlxSprite = PlayState.instance.modchartSprites.get(tag);
		if (target == null)
		{
			PlayState.instance.modchartSprites.remove(tag);
			return;
		}
		PlayState.instance.remove(target, true);
		target.kill();
		target.destroy();
		PlayState.instance.modchartSprites.remove(tag);
		#end
	}

	public static function cancelTween(tag:String)
	{
		#if LUA_ALLOWED
		if (PlayState.instance.modchartTweens.exists(tag))
		{
			PlayState.instance.modchartTweens.get(tag).cancel();
			PlayState.instance.modchartTweens.get(tag).destroy();
			PlayState.instance.modchartTweens.remove(tag);
		}
		#end
	}

	public static function tweenPrepare(tag:String, vars:String)
	{
		cancelTween(tag);
		var variables:Array<String> = vars.split('.');
		var sexyProp:Dynamic = LuaUtils.getObjectDirectly(variables[0]);
		if (variables.length > 1)
			sexyProp = LuaUtils.getVarInArray(LuaUtils.getPropertyLoop(variables), variables[variables.length - 1]);
		return sexyProp;
	}

	public static function cancelTimer(tag:String)
	{
		#if LUA_ALLOWED
		if (PlayState.instance.modchartTimers.exists(tag))
		{
			var theTimer:FlxTimer = PlayState.instance.modchartTimers.get(tag);
			theTimer.cancel();
			theTimer.destroy();
			PlayState.instance.modchartTimers.remove(tag);
		}
		#end
	}

	public static function getBuildTarget():String
	{
		#if windows
		return 'windows';
		#elseif linux
		return 'linux';
		#elseif mac
		return 'mac';
		#elseif hl
		return 'hashlink';
		#elseif (html5 || emscripten || nodejs || winjs || electron)
		return 'browser';
		#elseif android
		return 'android';
		#elseif webos
		return 'webos';
		#elseif tvos
		return 'tvos';
		#elseif watchos
		return 'watchos';
		#elseif air
		return 'air';
		#elseif flash
		return 'flash';
		#elseif (ios || iphonesim)
		return 'ios';
		#elseif neko
		return 'neko';
		#elseif switch
		return 'switch';
		#else
		return 'unknown';
		#end
	}

	// buncho string stuffs
	public static function getTweenTypeByString(?type:String = '')
	{
		switch (type.toLowerCase().trim())
		{
			case 'backward':
				return FlxTweenType.BACKWARD;
			case 'looping' | 'loop':
				return FlxTweenType.LOOPING;
			case 'persist':
				return FlxTweenType.PERSIST;
			case 'pingpong':
				return FlxTweenType.PINGPONG;
		}
		return FlxTweenType.ONESHOT;
	}

	public static function getTweenEaseByString(?ease:String = '')
	{
		return CoolUtil.getTweenEaseByString(ease);
	}

	public static function blendModeFromString(blend:String):BlendMode
	{
		switch (blend.toLowerCase().trim())
		{
			case 'add':
				return ADD;
			case 'alpha':
				return ALPHA;
			case 'darken':
				return DARKEN;
			case 'difference':
				return DIFFERENCE;
			case 'erase':
				return ERASE;
			case 'hardlight':
				return HARDLIGHT;
			case 'invert':
				return INVERT;
			case 'layer':
				return LAYER;
			case 'lighten':
				return LIGHTEN;
			case 'multiply':
				return MULTIPLY;
			case 'overlay':
				return OVERLAY;
			case 'screen':
				return SCREEN;
			case 'shader':
				return SHADER;
			case 'subtract':
				return SUBTRACT;
		}
		return NORMAL;
	}

	public static function typeToString(type:Int):String
	{
		#if LUA_ALLOWED
		switch (type)
		{
			case Lua.LUA_TBOOLEAN:
				return "boolean";
			case Lua.LUA_TNUMBER:
				return "number";
			case Lua.LUA_TSTRING:
				return "string";
			case Lua.LUA_TTABLE:
				return "table";
			case Lua.LUA_TFUNCTION:
				return "function";
		}
		if (type <= Lua.LUA_TNIL)
			return "nil";
		#end
		return "unknown";
	}

	public static function cameraFromString(cam:String):FlxCamera
	{
		var playState = PlayState.instance;
		if (playState == null)
			return FlxG.camera;
		if (cam == null)
			return playState.camGame;
		var key:String = cam.trim();
		if (playState.luaCameras != null && playState.luaCameras.exists(key))
		{
			var luaCam:FlxCamera = playState.luaCameras.get(key);
			if (luaCam != null)
				return luaCam;
		}
		switch (key.toLowerCase())
		{
			case 'camgame' | 'game':
				return playState.camGame;
			case 'camhud' | 'hud':
				return playState.camHUD;
			case 'camother' | 'other':
				return playState.camOther;
			case 'campause' | 'pause':
				return playState.camPause;
		}
		if (playState.luaCameras != null)
		{
			for (tag => luaCam in playState.luaCameras)
			{
				if (tag != null && luaCam != null && tag.toLowerCase() == key.toLowerCase())
					return luaCam;
			}
		}
		return playState.camGame;
	}
}

