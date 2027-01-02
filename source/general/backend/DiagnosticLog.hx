package general.backend;

/**
 * Plain-text diagnostic logging for script failures and popup dialogs.
 * Keeps the game running unchanged: every write is best-effort and any
 * logging failure is ignored.
 */
class DiagnosticLog
{
	public static var logFile(default, null):String = 'crash/novaflare-diagnostic.log';
	static var initialized:Bool = false;
	static var writing:Bool = false;
	static var recentEvents:Array<String> = [];
	static var lastErrorTimes:Map<String, Float> = new Map();
	static var lastErrorKeys:Int = 0;
	static inline var MAX_RECENT:Int = 150;
	static inline var MAX_TEXT_LENGTH:Int = 4000;
	static inline var MAX_LOG_BYTES:Float = 2 * 1024 * 1024;

	public static function init():Void
	{
		if (initialized)
			return;
		initialized = true;
		var commit:String = 'unknown';
		try
		{
			commit = Std.string(states.mainMenuState.MainMenuState.novaFlareEngineCommit);
		}
		catch (_:Dynamic) {}
		var header = '===== NovaFlare diagnostic log =====\n'
			+ 'build_commit=' + commit + '\n'
			+ 'started=' + Date.now() + '\n';
		#if sys
		try
		{
			header += 'cwd=' + Sys.getCwd() + '\n';
		}
		catch (_:Dynamic) {}
		try
		{
			header += 'system=' + Sys.systemName() + '\n';
		}
		catch (_:Dynamic) {}
		#end
		append(header);
		log('lifecycle', 'DiagnosticLog initialized');
	}

	public static function log(category:String, message:String):Void
	{
		append('[' + Date.now() + '][' + category + '] ' + truncate(message) + '\n');
	}

	public static function recent(category:String, message:String):Void
	{
		recentEvents.push('[' + Date.now() + '][' + category + '] ' + truncate(message));
		if (recentEvents.length > MAX_RECENT)
			recentEvents.shift();
	}

	public static function logPopup(title:String, message:String):Void
	{
		logError('popup', message, 'title=' + title);
	}

	public static function logError(category:String, error:Dynamic, ?context:String):Void
	{
		try
		{
			var lines:Array<String> = [];
			lines.push('');
			lines.push('----- [' + category + '] ' + Date.now() + ' -----');
			if (context != null && context.length > 0)
				lines.push('context=' + truncate(context));
			lines.push('error_type=' + safeType(error));
			lines.push('error=' + safeString(error));

			var nativeStack:String = '';
			#if cpp
			try
			{
				nativeStack = Std.string(haxe.NativeStackTrace.exceptionStack());
			}
			catch (_:Dynamic) {}
			#end
			if (nativeStack.length > 0 && nativeStack != 'null')
				lines.push('[native_exception_stack]\n' + truncate(nativeStack));

			var exceptionStack:String = '';
			try
			{
				exceptionStack = haxe.CallStack.toString(haxe.CallStack.exceptionStack(true));
			}
			catch (_:Dynamic) {}
			if (exceptionStack.length > 0)
				lines.push('[haxe_exception_stack]\n' + truncate(exceptionStack));

			var callStack:String = '';
			try
			{
				callStack = haxe.CallStack.toString(haxe.CallStack.callStack());
			}
			catch (_:Dynamic) {}
			if (callStack.length > 0)
				lines.push('[haxe_call_stack]\n' + truncate(callStack));

			var details:String = runtimeDetails();
			if (details.length > 0)
				lines.push('[runtime]\n' + details);
			if (recentEvents.length > 0)
				lines.push('[recent_events]\n' + recentEvents.join('\n'));
			append(lines.join('\n') + '\n');
		}
		catch (_:Dynamic) {}
	}

	public static function logErrorThrottled(key:String, category:String, error:Dynamic, ?context:String):Void
	{
		try
		{
			if (key == null)
				key = category + '|' + safeString(error);
			var now:Float = haxe.Timer.stamp();
			var last:Null<Float> = lastErrorTimes.get(key);
			if (last != null && now - last < 2.0)
				return;
			if (!lastErrorTimes.exists(key))
			{
				lastErrorKeys++;
				if (lastErrorKeys > 400)
				{
					lastErrorTimes.clear();
					lastErrorKeys = 0;
				}
			}
			lastErrorTimes.set(key, now);
			logError(category, error, context);
		}
		catch (_:Dynamic) {}
	}

	static function runtimeDetails():String
	{
		var lines:Array<String> = [];
		try
		{
			var playState = games.PlayState.instance;
			if (playState != null)
			{
				lines.push('songName=' + (playState.songName != null ? playState.songName : ''));
				lines.push('boyfriend=' + (playState.boyfriend != null ? playState.boyfriend.curCharacter : 'null'));
				lines.push('dad=' + (playState.dad != null ? playState.dad.curCharacter : 'null'));
				lines.push('gf=' + (playState.gf != null ? playState.gf.curCharacter : 'null'));
				#if LUA_ALLOWED
				if (playState.luaArray != null)
				{
					var scriptNames:Array<String> = [];
					for (luaScript in playState.luaArray)
					{
						if (luaScript != null)
							scriptNames.push(luaScript.scriptName + (luaScript.closed ? ' (closed)' : ''));
					}
					lines.push('luaScripts=' + scriptNames.join(', '));
				}
				#end
			}
		}
		catch (_:Dynamic) {}

		#if LUA_ALLOWED
		try
		{
			var currentLua = scripts.lua.FunkinLua.currentCallbackScript;
			if (currentLua != null)
				lines.push('currentLuaScript=' + currentLua.scriptName + ' lastLuaFunction=' + currentLua.lastCalledFunction);
		}
		catch (_:Dynamic) {}
		#end
		return lines.join('\n');
	}

	static function append(text:String):Void
	{
		if (text == null || text.length == 0)
			return;
		#if sys
		if (writing)
			return;
		writing = true;
		try
		{
			var directory:String = haxe.io.Path.directory(logFile);
			if (directory != null && directory.length > 0 && !sys.FileSystem.exists(directory))
				sys.FileSystem.createDirectory(directory);
			if (sys.FileSystem.exists(logFile) && sys.FileSystem.stat(logFile).size > MAX_LOG_BYTES)
			{
				var oldFile:String = logFile + '.old';
				if (sys.FileSystem.exists(oldFile))
					sys.FileSystem.deleteFile(oldFile);
				sys.FileSystem.rename(logFile, oldFile);
			}
			var output = sys.io.File.append(logFile, false);
			output.writeString(text);
			output.close();
		}
		catch (e:Dynamic)
		{
			trace('DiagnosticLog write failed: ' + e);
		}
		writing = false;
		#end
	}

	static function truncate(value:String):String
	{
		if (value == null)
			return 'null';
		if (value.length > MAX_TEXT_LENGTH)
			return value.substr(0, MAX_TEXT_LENGTH) + '...[truncated]';
		return value;
	}

	static function safeString(value:Dynamic):String
	{
		if (value == null)
			return 'null';
		try
		{
			return truncate(Std.string(value));
		}
		catch (e:Dynamic)
		{
			return '[unprintable: ' + truncate(Std.string(e)) + ']';
		}
	}

	static function safeType(value:Dynamic):String
	{
		try
		{
			return Std.string(Type.typeof(value));
		}
		catch (_:Dynamic)
		{
			return 'unknown';
		}
	}
}
