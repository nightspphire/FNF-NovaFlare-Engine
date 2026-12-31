package games.backend;

import haxe.Json;
import haxe.ds.ArraySort;

typedef MultiplayerCharacterEntry =
{
	var name:String;
	var folder:String;
	var imagePath:Null<String>;
	var xmlPath:Null<String>;
	var iconPath:Null<String>;
	var rightJsonPath:Null<String>;
	var leftJsonPath:Null<String>;
	var rightData:Dynamic;
	var leftData:Dynamic;
}

/**
 * Player characters taken from UMM-style `mods/multiplayer/characters/<name>/`
 * folders (and `<mod>/multiplayer/characters/<name>/` inside every mod).
 *
 * Every folder stores a Sparrow atlas (`character.png` + `character.xml`), a
 * `healthicon.png` and one character JSON per side (`left.json` / `right.json`).
 * The player uses `right.json`; `left.json` is read when `right.json` is missing.
 */
class MultiplayerCharacters
{
	public static inline var SAVE_KEY:String = 'multiplayerPlayer';

	/** Selected folder name, or '' for the chart's default player character. */
	public static var selected(default, null):String = '';

	static var loaded:Bool = false;
	static var cached:Array<MultiplayerCharacterEntry> = null;

	public static function loadSaved():Void
	{
		if (loaded)
			return;
		loaded = true;
		selected = '';
		try
		{
			if (FlxG.save != null && FlxG.save.data != null)
			{
				var saved:Dynamic = FlxG.save.data.multiplayerPlayer;
				if (saved != null)
					selected = Std.string(saved);
			}
		}
		catch (e:Dynamic) {}
	}

	public static function setSelected(name:String):Void
	{
		loadSaved();
		selected = name == null ? '' : name;
		try
		{
			if (FlxG.save != null && FlxG.save.data != null)
			{
				FlxG.save.data.multiplayerPlayer = selected;
				FlxG.save.flush();
			}
		}
		catch (e:Dynamic) {}
	}

	public static function getList(?forceRefresh:Bool = false):Array<MultiplayerCharacterEntry>
	{
		if (cached == null || forceRefresh)
			cached = scan();
		return cached;
	}

	public static function getSelectedEntry():Null<MultiplayerCharacterEntry>
	{
		loadSaved();
		if (selected == null || selected.length == 0)
			return null;

		return findEntry(selected);
	}

	/** Finds a UMM folder by name, case-insensitively. */
	public static function findEntry(name:String):Null<MultiplayerCharacterEntry>
	{
		if (name == null || name.length == 0)
			return null;
		var lower:String = name.toLowerCase();
		for (entry in getList())
			if (entry.name.toLowerCase() == lower)
				return entry;
		return null;
	}

	/**
	 * Moves the selection by `step` through `Default` and every found character.
	 * Returns the newly selected name ('' for the default player).
	 */
	public static function cycle(step:Int = 1):String
	{
		loadSaved();
		var list:Array<MultiplayerCharacterEntry> = getList();
		if (list.length == 0)
		{
			if (selected.length > 0)
				setSelected('');
			return selected;
		}

		var names:Array<String> = [''];
		for (entry in list)
			names.push(entry.name);

		var index:Int = names.indexOf(selected);
		if (index < 0)
			index = 0;
		index = (index + step) % names.length;
		if (index < 0)
			index += names.length;

		setSelected(names[index]);
		return selected;
	}

	/**
	 * Returns the JSON data for one side of a character, falling back to the
	 * other side's JSON when the requested one is missing.
	 */
	public static function getEntryData(entry:MultiplayerCharacterEntry, useLeft:Bool):Dynamic
	{
		if (entry == null)
			return null;
		var primary:Dynamic = useLeft ? entry.leftData : entry.rightData;
		if (primary != null)
			return primary;
		return useLeft ? entry.rightData : entry.leftData;
	}

	/**
	 * Lua/HScript files in a character folder that belong to one side.
	 * `<side>.lua` / `<side>.hx` and `character.*` run first, then any other
	 * script in the folder except the other side's `<other>.lua` / `<other>.hx`.
	 */
	public static function getSideScripts(entry:MultiplayerCharacterEntry, useLeft:Bool):Array<String>
	{
		var result:Array<String> = [];
		#if (sys && MODS_ALLOWED)
		if (entry == null || entry.folder == null)
			return result;

		var side:String = useLeft ? 'left' : 'right';
		var other:String = useLeft ? 'right' : 'left';
		var sideScripts:Array<String> = [];
		var otherScripts:Array<String> = [];

		var dirs:Array<String> = [entry.folder];
		var scriptsDir:Null<String> = resolveChildDir(entry.folder, 'scripts');
		if (scriptsDir != null)
			dirs.push(scriptsDir);

		for (dir in dirs)
		{
			var files:Array<String> = [];
			try
			{
				files = FileSystem.readDirectory(dir);
			}
			catch (e:Dynamic)
			{
				files = [];
			}
			ArraySort.sort(files, function(a:String, b:String):Int
			{
				var al:String = a.toLowerCase();
				var bl:String = b.toLowerCase();
				if (al < bl)
					return -1;
				if (al > bl)
					return 1;
				return 0;
			});

			for (file in files)
			{
				var lowerFile:String = file.toLowerCase();
				if (!lowerFile.endsWith('.lua') && !lowerFile.endsWith('.hx'))
					continue;

				var full:String = joinPath(dir, file);
				var isDir:Bool = false;
				try
				{
					isDir = FileSystem.isDirectory(full);
				}
				catch (e:Dynamic) {}
				if (isDir)
					continue;

				var dot:Int = lowerFile.lastIndexOf('.');
				var stem:String = dot > 0 ? lowerFile.substr(0, dot) : lowerFile;
				if (stem == other)
					continue;
				if (stem == side || stem == 'character')
					sideScripts.push(full);
				else
					otherScripts.push(full);
			}
		}

		result = sideScripts.concat(otherScripts);
		#end
		return result;
	}

	static function scan():Array<MultiplayerCharacterEntry>
	{
		var result:Array<MultiplayerCharacterEntry> = [];
		#if (sys && MODS_ALLOWED)
		var modsRoot:String = Paths.mods();
		var roots:Array<String> = [modsRoot];
		for (mod in Mods.getModDirectories())
		{
			var modDir:String = joinPath(modsRoot, mod);
			if (!roots.contains(modDir))
				roots.push(modDir);
		}

		// "mods/multiplayer/characters" (UMM layout) is checked first, then
		// every mod folder's own "multiplayer/characters".
		var bases:Array<String> = [];
		for (root in roots)
		{
			var multiplayerDir:Null<String> = resolveChildDir(root, 'multiplayer');
			if (multiplayerDir == null)
				continue;

			var charsDir:Null<String> = resolveChildDir(multiplayerDir, 'characters');
			var scanDir:String = charsDir != null ? charsDir : multiplayerDir;
			if (!bases.contains(scanDir))
				bases.push(scanDir);
		}

		var seen:Map<String, Bool> = new Map();
		for (base in bases)
		{
			var children:Array<String> = [];
			try
			{
				children = FileSystem.readDirectory(base);
			}
			catch (e:Dynamic)
			{
				children = [];
			}

			for (child in children)
			{
				var folder:String = joinPath(base, child);
				var isDir:Bool = false;
				try
				{
					isDir = FileSystem.isDirectory(folder);
				}
				catch (e:Dynamic) {}
				if (!isDir)
					continue;

				var name:String = child.trim();
				if (name.length == 0)
					continue;

				var key:String = name.toLowerCase();
				if (seen.exists(key))
					continue;

				var rightJsonPath:Null<String> = resolveChildFile(folder, 'right.json');
				var leftJsonPath:Null<String> = resolveChildFile(folder, 'left.json');
				var fallbackJsonPath:Null<String> = resolveChildFile(folder, 'character.json');
				if (rightJsonPath == null)
					rightJsonPath = fallbackJsonPath;
				if (leftJsonPath == null)
					leftJsonPath = fallbackJsonPath;

				var rightData:Dynamic = rightJsonPath != null ? parseCharacterJson(rightJsonPath) : null;
				var leftData:Dynamic = leftJsonPath != null ? parseCharacterJson(leftJsonPath) : null;
				if (rightData == null && leftData == null)
					continue;

				var imagePath:Null<String> = resolveChildFile(folder, 'character.png');
				var xmlPath:Null<String> = resolveChildFile(folder, 'character.xml');
				var iconPath:Null<String> = resolveChildFile(folder, 'healthicon.png');

				// Folders without their own atlas still work when the JSON points
				// at an atlas already installed in images/.
				var hasAtlas:Bool = imagePath != null && xmlPath != null;
				if (!hasAtlas && !hasJsonImage(rightData) && !hasJsonImage(leftData))
				{
					trace('MultiplayerCharacters: "$name" is missing character.png/character.xml');
					continue;
				}

				seen.set(key, true);
				result.push({
					name: name,
					folder: folder,
					imagePath: imagePath,
					xmlPath: xmlPath,
					iconPath: iconPath,
					rightJsonPath: rightJsonPath,
					leftJsonPath: leftJsonPath,
					rightData: rightData,
					leftData: leftData
				});
			}
		}

		ArraySort.sort(result, function(a:MultiplayerCharacterEntry, b:MultiplayerCharacterEntry):Int
		{
			var an:String = a.name.toLowerCase();
			var bn:String = b.name.toLowerCase();
			if (an < bn)
				return -1;
			if (an > bn)
				return 1;
			return 0;
		});
		#end
		return result;
	}

	#if (sys && MODS_ALLOWED)
	static function hasJsonImage(data:Dynamic):Bool
	{
		if (data == null || data.image == null)
			return false;
		return ('' + data.image).length > 0;
	}

	static function parseCharacterJson(path:String):Dynamic
	{
		var raw:String = null;
		try
		{
			raw = File.getContent(path);
		}
		catch (e:Dynamic)
		{
			trace('MultiplayerCharacters: could not read $path: $e');
			return null;
		}
		if (raw == null)
			return null;
		// Strip the UTF-8 BOM Windows editors like to add.
		if (raw.length > 0 && raw.charCodeAt(0) == 0xFEFF)
			raw = raw.substr(1);

		try
		{
			return Json.parse(raw);
		}
		catch (e:Dynamic)
		{
			// Retry without trailing commas, which some character JSONs have.
			try
			{
				var cleaned:String = ~/,\s*([}\]])/g.replace(raw, '$1');
				return Json.parse(cleaned);
			}
			catch (e2:Dynamic)
			{
				trace('MultiplayerCharacters: could not parse $path: $e2');
				return null;
			}
		}
	}

	static function joinPath(parent:String, child:String):String
	{
		if (parent == null || parent.length == 0)
			return child;
		var last:String = parent.charAt(parent.length - 1);
		if (last == '/' || last == '\\')
			return parent + child;
		return parent + '/' + child;
	}

	static function resolveChildDir(parent:String, name:String):Null<String>
	{
		var direct:String = joinPath(parent, name);
		try
		{
			if (FileSystem.exists(direct) && FileSystem.isDirectory(direct))
				return direct;
		}
		catch (e:Dynamic) {}

		#if !windows
		try
		{
			var lower:String = name.toLowerCase();
			for (entry in FileSystem.readDirectory(parent))
			{
				if (entry.toLowerCase() != lower)
					continue;
				var candidate:String = joinPath(parent, entry);
				if (FileSystem.exists(candidate) && FileSystem.isDirectory(candidate))
					return candidate;
			}
		}
		catch (e:Dynamic) {}
		#end
		return null;
	}

	static function resolveChildFile(parent:String, name:String):Null<String>
	{
		var direct:String = joinPath(parent, name);
		try
		{
			if (FileSystem.exists(direct) && !FileSystem.isDirectory(direct))
				return direct;
		}
		catch (e:Dynamic) {}

		#if !windows
		try
		{
			var lower:String = name.toLowerCase();
			for (entry in FileSystem.readDirectory(parent))
			{
				if (entry.toLowerCase() != lower)
					continue;
				var candidate:String = joinPath(parent, entry);
				if (FileSystem.exists(candidate) && !FileSystem.isDirectory(candidate))
					return candidate;
			}
		}
		catch (e:Dynamic) {}
		#end
		return null;
	}
	#end
}
