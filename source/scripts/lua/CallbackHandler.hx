#if LUA_ALLOWED
package scripts.lua;

class CallbackHandler
{
	static function findScriptForState(l:State):FunkinLua
	{
		if (PlayState.instance == null || PlayState.instance.luaArray == null)
			return null;
		var last:FunkinLua = FunkinLua.lastCalledScript;
		if (last != null && last.lua == l)
			return last;
		for (script in PlayState.instance.luaArray)
			if (script != null && script.lua == l)
				return script;
		return null;
	}

	public static function call(l:State, fname:String):Int
	{
		var previousCallbackScript:FunkinLua = FunkinLua.currentCallbackScript;
		FunkinLua.currentCallbackScript = findScriptForState(l);
		try
		{
			// trace('calling $fname');
			var cbf:Dynamic = Lua_helper.callbacks.get(fname);

			// Local functions have the lowest priority
			// This is to prevent a "for" loop being called in every single operation,
			// so that it only loops on reserved/special functions
			if (cbf == null)
			{
				// trace('checking last script');
				var last:FunkinLua = FunkinLua.lastCalledScript;
				if (last == null || last.lua != l)
				{
					// trace('looping thru scripts');
					for (script in PlayState.instance.luaArray)
						if (script != FunkinLua.lastCalledScript && script != null && script.lua == l)
						{
							// trace('found script');
							cbf = script.callbacks.get(fname);
							break;
						}
				}
				else
					cbf = last.callbacks.get(fname);
			}

			if (cbf == null)
			{
				FunkinLua.currentCallbackScript = previousCallbackScript;
				return 0;
			}

			var nparams:Int = Lua.gettop(l);
			var args:Array<Dynamic> = [];

			for (i in 0...nparams)
			{
				args[i] = Convert.fromLua(l, i + 1);
			}

			var ret:Dynamic = null;
			/* return the number of results */

			ret = Reflect.callMethod(null, cbf, args);

			if (ret != null)
			{
				FunkinLua.currentCallbackScript = previousCallbackScript;
				Convert.toLua(l, ret);
				return 1;
			}
		}
		catch (e:Dynamic)
		{
			var callbackScriptName:String = FunkinLua.currentCallbackScript != null ? FunkinLua.currentCallbackScript.scriptName : 'unknown';
			try
			{
				general.backend.DiagnosticLog.logError('lua.callback', e, 'callback=' + fname + '\nscript=' + callbackScriptName);
			}
			catch (_:Dynamic) {}
			FunkinLua.currentCallbackScript = previousCallbackScript;
			// if(Lua_helper.sendErrorsToLua) {LuaL.error(l, 'CALLBACK ERROR! ${if(e.message != null) e.message else e}');return 0;}
			trace(e);
			throw(e);
		}
		FunkinLua.currentCallbackScript = previousCallbackScript;
		return 0;
	}
}
#end
