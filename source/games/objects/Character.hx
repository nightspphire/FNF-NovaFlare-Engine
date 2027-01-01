package games.objects;

import haxe.Json;

import openfl.utils.AssetType;
import openfl.utils.Assets;

import flixel.graphics.frames.FlxAtlasFrames;
import flixel.util.FlxSort;

import general.backend.animation.PsychAnimationController;

import games.backend.MultiplayerCharacters;
import games.backend.MultiplayerCharacters.MultiplayerCharacterEntry;
import games.backend.Song;
import games.stages.objects.TankmenBG;

typedef CharacterFile =
{
	var animations:Array<AnimArray>;
	var image:String;
	var scale:Float;
	var sing_duration:Float;
	var healthicon:String;

	var position:Array<Float>;
	var camera_position:Array<Float>;

	var flip_x:Bool;
	var no_antialiasing:Bool;
	var healthbar_colors:Array<Int>;
	var vocals_file:String;
	@:optional var _editor_isPlayer:Null<Bool>;
}

typedef AnimArray =
{
	var anim:String;
	var name:String;
	var fps:Int;
	var loop:Bool;
	var indices:Array<Int>;
	var offsets:Array<Int>;
}

class Character extends FlxSprite
{
	#if sys
	static var __novaPerfTrace:Bool = Sys.getEnv("NOVAGC_PERF_TRACE") != null;
	#end
	/**
	 * In case a character is missing, it will use this on its place
	**/
	public static final DEFAULT_CHARACTER:String = 'bf';

	public var animOffsets:Map<String, Array<Dynamic>>;
	public var debugMode:Bool = false;
	public var extraData:Map<String, Dynamic> = new Map<String, Dynamic>();

	public var isPlayer:Bool = false;
	public var curCharacter:String = DEFAULT_CHARACTER;

	public var holdTimer:Float = 0;
	public var heyTimer:Float = 0;
	public var specialAnim:Bool = false;
	public var animationNotes:Array<Dynamic> = [];
	public var stunned:Bool = false;
	public var singDuration:Float = 4; // Multiplier of how long a character holds the sing pose
	public var idleSuffix:String = '';
	public var danceIdle:Bool = false; // Character use "danceLeft" and "danceRight" instead of "idle"
	public var skipDance:Bool = false;

	public var healthIcon:String = 'face';
	public var animationsArray:Array<AnimArray> = [];

	public var positionArray:Array<Float> = [0, 0];
	public var cameraPosition:Array<Float> = [0, 0];
	public var healthColorArray:Array<Int> = [255, 0, 0];

	public var missingCharacter:Bool = false;
	/** True when the character was loaded from mod files rather than base shared assets. */
	public var custom:Bool = false;
	/** Compatibility alias used by several Lua/HScript mods. */
	public var Custom:Bool = false;
	// public var missingText:FlxText;
	public var hasMissAnimations:Bool = false;
	public var vocalsFile:String = '';

	/** Folder name of the UMM-style multiplayer character loaded for the player. */
	public var multiplayerName:String = '';
	/** Folder path of the loaded UMM character, for scripts and relative assets. */
	public var multiplayerFolder:String = '';
	/** Absolute path of the multiplayer folder's healthicon.png, when it has one. */
	public var multiplayerIconPath:String = null;
	/** Taunt animation names for keys 1-4 (UMM character JSON `taunts`). */
	public var taunts:Array<String> = [];
	/** UMM entry this character was loaded from, for side flips. */
	public var multiplayerEntry:MultiplayerCharacterEntry = null;
	/** Whether the current UMM JSON is the left/opponent side. */
	public var multiplayerUseLeft:Bool = false;

	// Used on Character Editor
	public var imageFile:String = '';
	public var jsonScale:Float = 1;
	public var noAntialiasing:Bool = false;
	public var originalFlipX:Bool = false;
	public var editorIsPlayer:Null<Bool> = null;

	public function new(x:Float, y:Float, ?character:String = 'bf', ?isPlayer:Bool = false, ?isPlayer2:Bool = false)
	{
		super(x, y);

		animation = new PsychAnimationController(this);

		animOffsets = new Map<String, Array<Dynamic>>();
		this.isPlayer = isPlayer;
		var loadedMultiplayer:Bool = false;
		if (isPlayer2 && character != null && character.length > 0)
		{
			var ummEntry:MultiplayerCharacterEntry = MultiplayerCharacters.findEntry(character);
			if (ummEntry != null)
				loadedMultiplayer = loadMultiplayerCharacter(ummEntry, !isPlayer);
		}
		if (!loadedMultiplayer)
			changeCharacter(character);

		switch (curCharacter)
		{
			case 'pico-speaker':
				skipDance = true;
				loadMappedAnims();
				playAnim("shoot1");
			case 'pico-blazin', 'darnell-blazin':
				skipDance = true;
		}
	}

	public function changeCharacter(character:String)
	{
		// UMM multiplayer characters stay for the whole song; chart events and
		// scripts must not replace them.
		if (multiplayerName != null && multiplayerName.length > 0)
			return;

		animationsArray = [];
		animOffsets = [];
		multiplayerEntry = null;
		multiplayerUseLeft = false;
		curCharacter = character;
		custom = false;
		Custom = false;
		missingCharacter = false;
		var characterPath:String = 'characters/$character.json';

		var path:String = Paths.getPath(characterPath, TEXT);
		#if MODS_ALLOWED
		if (!FileSystem.exists(path))
		#else
		if (!Assets.exists(path))
		#end
		{
			path = Paths.getSharedPath('characters/' + DEFAULT_CHARACTER +
				'.json'); // If a character couldn't be found, change him to BF just to prevent a crash
			missingCharacter = !(character != null && character.toLowerCase().startsWith('bf'));
			// missingText = new FlxText(0, 0, 300, 'ERROR:\n$character.json', 16);
			// missingText.alignment = CENTER;
		}

		try
		{
			#if MODS_ALLOWED
			loadCharacterFile(Json.parse(File.getContent(path)));
			#else
			loadCharacterFile(Json.parse(Assets.getText(path)));
			#end
		}
		catch (e:Dynamic)
		{
			trace('Error loading character file of "$character": $e');
		}

		skipDance = false;
		hasMissAnimations = hasAnimation('singLEFTmiss') || hasAnimation('singDOWNmiss') || hasAnimation('singUPmiss') || hasAnimation('singRIGHTmiss');
		recalculateDanceIdle();
		dance();
	}

	public function loadCharacterFile(json:Dynamic)
	{
		isAnimateAtlas = false;

		#if flxanimate
		var animToFind:String = Paths.getPath('images/' + json.image + '/Animation.json', TEXT);
		if (#if MODS_ALLOWED FileSystem.exists(animToFind) || #end Assets.exists(animToFind))
			isAnimateAtlas = true;
		#end

		scale.set(1, 1);
		updateHitbox();

		if (!isAnimateAtlas)
		{
			frames = Paths.getMultiAtlas(json.image.split(','));
		}
		#if flxanimate
		else
		{
			atlas = new FlxAnimate();
			atlas.showPivot = false;
			try
			{
				Paths.loadAnimateAtlas(atlas, json.image);
			}
			catch (e:haxe.Exception)
			{
				FlxG.log.warn('Could not load atlas ${json.image}: $e');
				trace(e.stack);
			}
		}
		#end

		applyCharacterJson(json);
	}

	public function applyCharacterJson(json:Dynamic)
	{
		imageFile = json.image;
		jsonScale = json.scale;
		if (json.scale != 1)
		{
			scale.set(jsonScale, jsonScale);
			updateHitbox();
		}

		// positioning
		positionArray = json.position;
		cameraPosition = json.camera_position;

		// data
		healthIcon = json.healthicon;
		singDuration = json.sing_duration;
		flipX = (json.flip_x != isPlayer);
		healthColorArray = (json.healthbar_colors != null && json.healthbar_colors.length > 2) ? json.healthbar_colors : [161, 161, 161];
		vocalsFile = json.vocals_file != null ? json.vocals_file : '';
		originalFlipX = (json.flip_x == true);
		editorIsPlayer = json._editor_isPlayer;

		taunts = [];
		if (json.taunts != null && Std.isOfType(json.taunts, Array))
		{
			final rawTaunts:Array<Dynamic> = cast json.taunts;
			for (taunt in rawTaunts)
				taunts.push(taunt == null ? '' : '' + taunt);
		}

		// antialiasing
		noAntialiasing = (json.no_antialiasing == true);
		antialiasing = ClientPrefs.data.antialiasing ? !noAntialiasing : false;

		// animations
		animationsArray = json.animations == null ? [] : json.animations;
		if (animationsArray.length > 0)
		{
			for (anim in animationsArray)
			{
				var animAnim:String = '' + anim.anim;
				var animName:String = '' + anim.name;
				var animFps:Int = anim.fps;
				var animLoop:Bool = !!anim.loop; // Bruh
				var animIndices:Array<Int> = anim.indices;

				if (!isAnimateAtlas)
				{
					if (animIndices != null && animIndices.length > 0)
						animation.addByIndices(animAnim, animName, animIndices, "", animFps, animLoop);
					else
						animation.addByPrefix(animAnim, animName, animFps, animLoop);
				}
				#if flxanimate
				else
				{
					if (animIndices != null && animIndices.length > 0)
						atlas.addFrameSequence({anim: animAnim, name: animName, indices: animIndices, fps: animFps, loop: animLoop});
					else
						atlas.anim.addBySymbol(animAnim, animName, animFps, animLoop);
				}
				#end

				if (anim.offsets != null && anim.offsets.length > 1)
					addOffset(anim.anim, anim.offsets[0], anim.offsets[1]);
				else
					addOffset(anim.anim, 0, 0);
			}
		}
		#if flxanimate
		if (isAnimateAtlas)
			copyAtlasValues();
		#end
		// trace('Loaded file to character ' + curCharacter);
	}

	/**
	 * Loads a UMM-style multiplayer character (mods/multiplayer/characters/<name>).
	 * The folder's own character.png/character.xml atlas is used when present,
	 * otherwise the character JSON's `image` is resolved like a normal character.
	 * Returns false when the character could not be loaded.
	 */
	public function loadMultiplayerCharacter(entry:MultiplayerCharacterEntry, ?useLeft:Bool = false):Bool
	{
		var json:Dynamic = MultiplayerCharacters.getEntryData(entry, useLeft);
		if (entry == null || json == null)
			return false;

		if (json.position == null) json.position = [0, 0];
		if (json.camera_position == null) json.camera_position = [0, 0];
		if (json.healthicon == null) json.healthicon = 'face';
		if (json.sing_duration == null) json.sing_duration = 4;
		if (json.flip_x == null) json.flip_x = false;
		if (json.scale == null) json.scale = 1;
		if (json.no_antialiasing == null) json.no_antialiasing = false;
		if (json.animations == null) json.animations = [];

		multiplayerName = '';
		multiplayerFolder = '';
		multiplayerIconPath = null;
		taunts = [];
		idleSuffix = '';
		isAnimateAtlas = false;
		missingCharacter = false;
		custom = false;
		Custom = false;
		animationsArray = [];
		animOffsets = [];
		scale.set(1, 1);
		updateHitbox();

		try
		{
			var loadedFrames:FlxAtlasFrames = null;
			#if sys
			if (entry.imagePath != null && entry.xmlPath != null
				&& FileSystem.exists(entry.imagePath) && FileSystem.exists(entry.xmlPath))
			{
				var graphic = Paths.cacheBitmap(entry.imagePath);
				if (graphic != null)
					loadedFrames = FlxAtlasFrames.fromSparrow(graphic, File.getContent(entry.xmlPath));
			}
			#end
			if (loadedFrames == null)
			{
				var imageName:String = json.image != null ? '' + json.image : '';
				if (imageName.length < 1)
					return false;
				loadedFrames = Paths.getMultiAtlas(imageName.split(','));
			}
			if (loadedFrames == null)
				return false;

			frames = loadedFrames;
			curCharacter = entry.name;
			multiplayerName = entry.name;
			multiplayerFolder = entry.folder != null ? entry.folder : '';
			multiplayerIconPath = entry.iconPath;
			multiplayerEntry = entry;
			multiplayerUseLeft = useLeft;
			custom = true;
			Custom = true;
			applyCharacterJson(json);
		}
		catch (e:Dynamic)
		{
			trace('Error loading multiplayer character "${entry.name}": $e');
			multiplayerName = '';
			multiplayerFolder = '';
			multiplayerIconPath = null;
			multiplayerEntry = null;
			multiplayerUseLeft = false;
			custom = false;
			Custom = false;
			return false;
		}

		hasMissAnimations = hasAnimation('singLEFTmiss') || hasAnimation('singDOWNmiss') || hasAnimation('singUPmiss') || hasAnimation('singRIGHTmiss');
		recalculateDanceIdle();
		dance();
		return true;
	}

	/**
	 * Flips a UMM character to its other side JSON (left.json <-> right.json).
	 * Returns false when this character was not loaded from a UMM folder.
	 */
	public function flipMultiplayerCharacter():Bool
	{
		if (multiplayerEntry == null)
			return false;
		var previousFlip:Bool = flipX;
		if (!loadMultiplayerCharacter(multiplayerEntry, !multiplayerUseLeft))
			return false;
		flipX = !previousFlip;
		return true;
	}

	override function update(elapsed:Float)
	{
		#if sys
		var __novaStarted = __novaPerfTrace ? haxe.Timer.stamp() : 0.0;
		var __novaBeforeSuper = 0.0;
		var __novaAfterSuper = 0.0;
		#end
		if (isAnimateAtlas)
			atlas.update(elapsed);

		if (debugMode
			|| (!isAnimateAtlas && animation.curAnim == null)
			|| (isAnimateAtlas && (atlas.anim.curInstance == null || atlas.anim.curSymbol == null)))
		{
			super.update(elapsed);
			return;
		}

		if (heyTimer > 0)
		{
			var rate:Float = (PlayState.instance != null ? PlayState.instance.playbackRate : 1.0);
			heyTimer -= elapsed * rate;
			if (heyTimer <= 0)
			{
				var anim:String = getAnimationName();
				if (specialAnim && (anim == 'hey' || anim == 'cheer'))
				{
					specialAnim = false;
					dance();
				}
				heyTimer = 0;
			}
		}
		else if (specialAnim && isAnimationFinished())
		{
			specialAnim = false;
			dance();
		}
		else if (getAnimationName().endsWith('miss') && isAnimationFinished())
		{
			dance();
			finishAnimation();
		}

		switch (curCharacter)
		{
			case 'pico-speaker':
				if (animationNotes.length > 0 && Conductor.songPosition > animationNotes[0][0])
				{
					var noteData:Int = 1;
					if (animationNotes[0][1] > 2)
						noteData = 3;

					noteData += FlxG.random.int(0, 1);
					playAnim('shoot' + noteData, true);
					animationNotes.shift();
				}
				if (isAnimationFinished())
					playAnim(getAnimationName(), false, false, animation.curAnim.frames.length - 3);
		}

		if (getAnimationName().startsWith('sing'))
			holdTimer += elapsed;
		else if (isPlayer)
			holdTimer = 0;

		// In opponent mode the right-side sprite still has isPlayer set, but the bot sings for it.
		if ((!isPlayer || (ClientPrefs.data.playOpponent && games.PlayState.instance != null && games.PlayState.instance.boyfriend == this))
			&& holdTimer >= Conductor.stepCrochet * (0.0011 #if FLX_PITCH / (FlxG.sound.music != null ? FlxG.sound.music.pitch : 1) #end) * singDuration)
		{
			dance();
			holdTimer = 0;
		}

		var name:String = getAnimationName();
		if (isAnimationFinished() && hasAnimation('$name-loop'))
			playAnim('$name-loop');

		#if sys
		if (__novaPerfTrace) __novaBeforeSuper = haxe.Timer.stamp();
		#end
		super.update(elapsed);
		#if sys
		if (__novaPerfTrace)
		{
			__novaAfterSuper = haxe.Timer.stamp();
			var __novaElapsed = __novaAfterSuper - __novaStarted;
			if (__novaElapsed >= 0.01)
				Sys.println('perf:Character.update character=$curCharacter anim=$_lastPlayedAnimation elapsed_ms=${Math.round(__novaElapsed * 1000)} super_ms=${Math.round((__novaAfterSuper - __novaBeforeSuper) * 1000)}');
		}
		#end
	}

	inline public function isAnimationNull():Bool
	{
		return !isAnimateAtlas ? (animation.curAnim == null) : (atlas.anim.curInstance == null || atlas.anim.curSymbol == null);
	}

	var _lastPlayedAnimation:String;

	inline public function getAnimationName():String
	{
		return _lastPlayedAnimation;
	}

	public function isAnimationFinished():Bool
	{
		if (isAnimationNull())
			return false;
		return !isAnimateAtlas ? animation.curAnim.finished : atlas.anim.finished;
	}

	public function finishAnimation():Void
	{
		if (isAnimationNull())
			return;

		if (!isAnimateAtlas)
			animation.curAnim.finish();
		else
			atlas.anim.curFrame = atlas.anim.length - 1;
	}

	public function hasAnimation(anim:String):Bool
	{
		return animOffsets.exists(anim);
	}

	public var animPaused(get, set):Bool;

	private function get_animPaused():Bool
	{
		if (isAnimationNull())
			return false;
		return !isAnimateAtlas ? animation.curAnim.paused : atlas.anim.isPlaying;
	}

	private function set_animPaused(value:Bool):Bool
	{
		if (isAnimationNull())
			return value;
		if (!isAnimateAtlas)
			animation.curAnim.paused = value;
		else
		{
			if (value)
				atlas.pauseAnimation();
			else
				atlas.resumeAnimation();
		}

		return value;
	}

	public var danced:Bool = false;

	/**
	 * FOR GF DANCING SHIT
	 */
	public function dance()
	{
		if (!debugMode && !skipDance && !specialAnim)
		{
			if (danceIdle)
			{
				danced = !danced;

				if (danced)
					playAnim('danceRight' + idleSuffix);
				else
					playAnim('danceLeft' + idleSuffix);
			}
			else if (hasAnimation('idle' + idleSuffix) || hasAnimation('idle'))
				playAnim('idle' + idleSuffix);
		}
	}

	/**
	 * Returns the animation that should actually play. When a chart asks for a
	 * suffixed animation the character does not have (for example `singLEFT-alt`
	 * on a character without alt sprites), falls back to its base animation
	 * (`singLEFT`, then `singLEFTmiss` for a missing miss animation).
	 */
	public function resolveAnimationName(anim:String):String
	{
		if (anim == null || hasAnimation(anim))
			return anim;

		var candidate:String = anim;
		while (true)
		{
			var dash:Int = candidate.lastIndexOf('-');
			if (dash > 0)
			{
				var base:String = candidate.substr(0, dash);
				if (hasAnimation(base))
					return base;
			}
			if (candidate.endsWith('miss') && candidate.length > 4)
			{
				var base:String = candidate.substr(0, candidate.length - 4);
				if (hasAnimation(base))
					return base;
			}
			if (dash > 0)
			{
				candidate = candidate.substr(0, dash);
				continue;
			}
			break;
		}
		return anim;
	}

	public function playAnim(AnimName:String, Force:Bool = false, Reversed:Bool = false, Frame:Int = 0):Void
	{
		#if sys
		var __novaStarted = __novaPerfTrace ? haxe.Timer.stamp() : 0.0;
		#end
		var resolvedAnim:String = resolveAnimationName(AnimName);
		specialAnim = false;
		if (!isAnimateAtlas)
		{
			animation.play(resolvedAnim, Force, Reversed, Frame);
		}
		else
		{
			atlas.anim.play(resolvedAnim, Force, Reversed, Frame);
			atlas.update(0);
		}
		_lastPlayedAnimation = resolvedAnim;

		if (hasAnimation(resolvedAnim))
		{
			var daOffset = animOffsets.get(resolvedAnim);
			offset.set(daOffset[0], daOffset[1]);
		}
		// else offset.set(0, 0);

		if (curCharacter.startsWith('gf-') || curCharacter == 'gf')
		{
			if (resolvedAnim == 'singLEFT')
				danced = true;
			else if (resolvedAnim == 'singRIGHT')
				danced = false;

			if (resolvedAnim == 'singUP' || resolvedAnim == 'singDOWN')
				danced = !danced;
		}
		#if sys
		if (__novaPerfTrace)
		{
			var __novaElapsed = haxe.Timer.stamp() - __novaStarted;
			if (__novaElapsed >= 0.01)
				Sys.println('perf:Character.playAnim character=$curCharacter anim=$AnimName elapsed_ms=${Math.round(__novaElapsed * 1000)}');
		}
		#end
	}

	function loadMappedAnims():Void
	{
		try
		{
			var songData:SwagSong = Song.getChart('picospeaker', Paths.formatToSongPath(Song.loadedSongName), true); // 附属文件
			if (songData != null)
				for (section in songData.notes)
					for (songNotes in section.sectionNotes)
						animationNotes.push(songNotes);

			TankmenBG.animationNotes = animationNotes;
			animationNotes.sort(sortAnims);
		}
		catch (e:Dynamic)
		{
		}
	}

	function sortAnims(Obj1:Array<Dynamic>, Obj2:Array<Dynamic>):Int
	{
		return FlxSort.byValues(FlxSort.ASCENDING, Obj1[0], Obj2[0]);
	}

	public var danceEveryNumBeats:Int = 2;

	private var settingCharacterUp:Bool = true;

	public function recalculateDanceIdle()
	{
		var lastDanceIdle:Bool = danceIdle;
		var hasDanceIdle:Bool = (hasAnimation('danceLeft' + idleSuffix) && hasAnimation('danceRight' + idleSuffix));
		if (!hasDanceIdle && idleSuffix.length > 0)
			hasDanceIdle = (hasAnimation('danceLeft') && hasAnimation('danceRight'));
		danceIdle = hasDanceIdle;

		if (settingCharacterUp)
		{
			danceEveryNumBeats = (danceIdle ? 1 : 2);
		}
		else if (lastDanceIdle != danceIdle)
		{
			var calc:Float = danceEveryNumBeats;
			if (danceIdle)
				calc /= 2;
			else
				calc *= 2;

			danceEveryNumBeats = Math.round(Math.max(calc, 1));
		}
		settingCharacterUp = false;
	}

	public function addOffset(name:String, x:Float = 0, y:Float = 0)
	{
		animOffsets[name] = [x, y];
	}

	public function quickAnimAdd(name:String, anim:String)
	{
		animation.addByPrefix(name, anim, 24, false);
	}

	// Atlas support
	// special thanks ne_eo for the references, you're the goat!!
	@:allow(developer.editors.CharacterEditorState)
	public var isAnimateAtlas(default, null):Bool = false;
	#if flxanimate
	public var atlas:FlxAnimate;

	public override function draw()
	{
		#if sys
		var __novaStarted = __novaPerfTrace ? haxe.Timer.stamp() : 0.0;
		#end
		var lastAlpha:Float = alpha;
		var lastColor:FlxColor = color;
		if (missingCharacter)
		{
			alpha *= 0.6;
			color = FlxColor.BLACK;
		}

		if (isAnimateAtlas)
		{
			if (atlas.anim.curInstance != null)
			{
				copyAtlasValues();
				atlas.draw();
				alpha = lastAlpha;
				color = lastColor;
				/*
					if(missingCharacter && visible)
					{
						missingText.x = getMidpoint().x - 150;
						missingText.y = getMidpoint().y - 10;
						missingText.draw();
				}*/
			}
			#if sys
			if (__novaPerfTrace)
			{
				var __novaElapsed = haxe.Timer.stamp() - __novaStarted;
				if (__novaElapsed >= 0.01)
					Sys.println('perf:Character.draw character=$curCharacter anim=$_lastPlayedAnimation atlas=true elapsed_ms=${Math.round(__novaElapsed * 1000)}');
			}
			#end
			return;
		}
		super.draw();
		#if sys
		if (__novaPerfTrace)
		{
			var __novaElapsed = haxe.Timer.stamp() - __novaStarted;
			if (__novaElapsed >= 0.01)
				Sys.println('perf:Character.draw character=$curCharacter anim=$_lastPlayedAnimation atlas=false elapsed_ms=${Math.round(__novaElapsed * 1000)}');
		}
		#end
		if (missingCharacter && visible)
		{
			alpha = lastAlpha;
			color = lastColor;
			// missingText.x = getMidpoint().x - 150;
			// missingText.y = getMidpoint().y - 10;
			// missingText.draw();
		}
	}

	public function copyAtlasValues()
	{
		@:privateAccess
		{
			atlas.cameras = cameras;
			atlas.scrollFactor = scrollFactor;
			atlas.scale = scale;
			atlas.offset = offset;
			atlas.origin = origin;
			atlas.x = x;
			atlas.y = y;
			atlas.angle = angle;
			atlas.alpha = alpha;
			atlas.visible = visible;
			atlas.flipX = flipX;
			atlas.flipY = flipY;
			atlas.shader = shader;
			atlas.antialiasing = antialiasing;
			atlas.colorTransform = colorTransform;
			atlas.color = color;
		}
	}

	public override function destroy()
	{
		atlas = FlxDestroyUtil.destroy(atlas);
		super.destroy();
	}
	#end
}

