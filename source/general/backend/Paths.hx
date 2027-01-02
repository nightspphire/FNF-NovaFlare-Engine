package general.backend;

import haxe.Json;

import sys.thread.Mutex;

import openfl.display.BitmapData;
import openfl.utils.AssetType;
import openfl.utils.Assets;
import openfl.system.System;
import openfl.geom.Rectangle;
import openfl.media.Sound;

import flixel.graphics.frames.FlxFrame.FlxFrameAngle;
import flixel.graphics.frames.FlxFramesCollection;
import flixel.graphics.frames.FlxFramesCollection.FlxFrameCollectionType;
import flixel.graphics.frames.FlxAtlasFrames;
import flixel.graphics.FlxGraphic;
import flixel.math.FlxRect;
import flixel.math.FlxPoint;
import flixel.graphics.frames.FlxFrame;

//import general.backend.Cache; 用于拆分path代码功能过于冗杂的问题

class Paths
{
	inline public static var SOUND_EXT = #if web "mp3" #else "ogg" #end;
	inline public static var VIDEO_EXT = "mp4";

	inline static function trackedPath(path:String):String
	{
		DeepDebugTracker.recordResolved(path);
		return path;
	}

	/** Legacy aliases used by mod scripts that inspect or trim the asset cache. */
	public static var currentTrackedAssets:Map<String, FlxGraphic> = Cache.currentTrackedAssets;
	public static var localTrackedAssets:Array<String> = Cache.localTrackedAssets;

	static function getCachedGraphic(file:String):FlxGraphic
	{
		if (file == null || !Cache.currentTrackedAssets.exists(file))
			return null;
		final graphic:FlxGraphic = Cache.currentTrackedAssets.get(file);
		if (graphic == null || graphic.isDestroyed || graphic.bitmap == null)
		{
			Cache.currentTrackedAssets.remove(file);
			Cache.untrackLocalAsset(file);
			try
			{
				if (FlxG.bitmap != null)
				{
					final bitmapCache:Map<String, FlxGraphic> = @:privateAccess FlxG.bitmap._cache;
					if (bitmapCache.get(file) == graphic)
						bitmapCache.remove(file);
				}
			}
			catch (e:Dynamic) {}
			Cache.pruneDestroyedFrames();
			return null;
		}
		return graphic;
	}

	static function releaseGraphicWhenUnused(graphic:FlxGraphic):Void
	{
		if (graphic == null || graphic.isDestroyed)
			return;

		// Cache clearing can overlap the old state's final update/draw. Keep
		// active sprites valid and let the final owner release the graphic.
		graphic.persist = false;
		graphic.destroyOnNoUse = true;
	}

	public static function clearStoredMemory()
	{
		var clearStarted:Float = haxe.Timer.stamp();
		// clear anything not in the tracked assets list
		@:privateAccess
		for (key in FlxG.bitmap._cache.keys())
		{
			if (key == null) continue;
			var obj = FlxG.bitmap._cache.get(key);
			if (obj != null && !Cache.currentTrackedAssets.exists(key))
			{
				releaseGraphicWhenUnused(obj);
			}
		}

		// clear all frames that are cached
		for (key in Cache.currentTrackedFrames.keys())
		{
			if (key == null) continue;
			var cached = Cache.currentTrackedFrames.get(key);
			if (cached == null) continue;

			var graphic = cached.graphic;
			if (graphic == null && cached.frame != null)
				graphic = cached.frame.parent;

			releaseGraphicWhenUnused(graphic);
		}

		for (key in Cache.currentTrackedAnims.keys())
		{
			if (key == null) continue;
			var obj = Cache.currentTrackedAnims.get(key);
			if (obj != null)
			{
				obj.destroy();
			}
		}

		soundMutex.acquire();
		final unusedSounds = [for (key in Cache.currentTrackedSounds.keys())
			if (key != null && !Cache.isLocalAsset(key) && !Cache.dumpExclusions.contains(key)) key];
		for (key in unusedSounds)
			removeCachedSound(key);
		soundMutex.release();

		// flags everything to be cleared out next unused memory clear
		Cache.resetLocalAssets();
		final trackedKeys = [for (key in Cache.currentTrackedAssets.keys()) key];
		for (key in trackedKeys)
		{
			var graphic = Cache.currentTrackedAssets.get(key);
			if (graphic == null || graphic.isDestroyed || graphic.bitmap == null)
				Cache.currentTrackedAssets.remove(key);
		}
		Cache.pruneDestroyedFrames();
		Cache.currentTrackedFrames = [];
		Cache.currentTrackedAnims = [];
		#if !html5 openfl.Assets.cache.clear("songs"); #end
	}

	public static function clearSongAudioCache():Void
	{
		soundMutex.acquire();
		final songKeys = [for (key in songSoundIds.keys()) if (!Cache.dumpExclusions.contains(key)) key];
		for (key in songKeys)
		{
			removeCachedSound(key);
			Cache.untrackLocalAsset(key);
		}
		soundMutex.release();
	}

	static function removeCachedSound(key:String):Void
	{
		final assetId = songSoundIds.get(key);
		if (Assets.cache != null)
		{
			if (assetId != null)
				Assets.cache.removeSound(assetId);
			else
				Assets.cache.clear(key);
		}
		Cache.currentTrackedSounds.remove(key);
		songSoundIds.remove(key);
	}

	/// haya I love you for the base cache dump I took to the max
	public static function clearUnusedMemory(?requestMajorGc:Bool = false)
	{
		var clearStarted:Float = haxe.Timer.stamp();
		// clear non local assets in the tracked assets list
		for (key in Cache.currentTrackedAssets.keys())
		{
			// if it is not currently contained within the used local assets
			if (!Cache.isLocalAsset(key) && !Cache.dumpExclusions.contains(key))
			{
				var obj = Cache.currentTrackedAssets.get(key);
				@:privateAccess
				if (obj != null)
				{
					Cache.currentTrackedAssets.remove(key);
					releaseGraphicWhenUnused(obj);
				}
			}
		}

		// Ordinary page transitions only release caches. A forced full cycle can
		// still have a short remark pause, so let NovaGC's allocation/promotion
		// policy schedule it unless a caller explicitly requests memory pressure
		// relief. This prevents every menu switch from creating a GC hitch.
		if (requestMajorGc)
			#if legacy_gc_compare
			//cpp.vm.Gc.run(true);
			#else
			//GCManager.requestFull();
			#end

			cpp.vm.Gc.run(true);
	}

	///////////////////////////////////////////上面是缓存清除功能，下面是路径功能

	static public var currentLevel:String;
	static public function setCurrentLevel(name:String)
	{
		currentLevel = name.toLowerCase();
	}

	#if (sys && !windows)
	inline static function isJsonPath(file:String):Bool
	{
		return file != null && file.toLowerCase().endsWith('.json');
	}

	/**
	 * Resolves a relative path below a known root without changing the logical
	 * asset ID. Non-Windows filesystems preserve filename case, while Psych/NF
	 * chart IDs are deliberately normalized to lowercase.
	 */
	static function resolveCaseInsensitiveChild(root:String, relativePath:String):Null<String>
	{
		if (root == null || relativePath == null || !FileSystem.exists(root) || !FileSystem.isDirectory(root))
			return null;

		var relative:String = relativePath.replace('\\', '/');
		var exact:String = (root.endsWith('/') ? root : root + '/') + relative;
		if (FileSystem.exists(exact))
			return exact;

		var current:String = root;
		for (segment in relative.split('/'))
		{
			if (segment.length == 0 || segment == '.')
				continue;
			// All callers provide asset-relative paths. Never let a compatibility
			// lookup escape the mod/shared root.
			if (segment == '..' || !FileSystem.exists(current) || !FileSystem.isDirectory(current))
				return null;

			var direct:String = (current.endsWith('/') ? current : current + '/') + segment;
			if (FileSystem.exists(direct))
			{
				current = direct;
				continue;
			}

			var matched:String = null;
			var lowerSegment:String = segment.toLowerCase();
			var entries:Array<String>;
			try
			{
				entries = FileSystem.readDirectory(current);
			}
			catch (_:Dynamic)
			{
				return null;
			}

			for (entry in entries)
			{
				if (entry.toLowerCase() != lowerSegment)
					continue;

				// If two entries differ only by case, do not guess which file the
				// mod intended. An exact path would already have returned above.
				if (matched != null && matched != entry)
					return null;
				matched = entry;
			}

			if (matched == null)
				return null;
			current = (current.endsWith('/') ? current : current + '/') + matched;
		}

		return FileSystem.exists(current) ? current : null;
	}

	static function resolveCaseInsensitiveModFile(key:String):Null<String>
	{
		var roots:Array<String> = [];
		if (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
			roots.push(mods(Mods.currentModDirectory));

		for (mod in Mods.getGlobalMods())
		{
			var root:String = mods(mod);
			if (!roots.contains(root))
				roots.push(root);
		}

		var modsRoot:String = mods();
		if (!roots.contains(modsRoot))
			roots.push(modsRoot);

		var sharedRoot:String = #if mobile Sys.getCwd() + #end 'assets/shared';
		if (!roots.contains(sharedRoot))
			roots.push(sharedRoot);

		for (root in roots)
		{
			var resolved:String = resolveCaseInsensitiveChild(root, key);
			if (resolved != null)
				return trackedPath(resolved);
		}
		return null;
	}

	static function resolveCaseInsensitiveAssetId(path:String, type:AssetType):String
	{
		if (Assets.exists(path, type))
			return path;

		var matched:String = null;
		var lowerPath:String = path.toLowerCase();
		for (assetId in Assets.list(type))
		{
			if (assetId.toLowerCase() != lowerPath)
				continue;
			if (matched != null && matched != assetId)
				return path;
			matched = assetId;
		}
		return matched != null ? matched : path;
	}
	#end

	public static function getPath(file:String, ?type:AssetType = TEXT, ?library:Null<String> = null, ?modsAllowed:Bool = true):String
	{
		if (type == null)
			type = TEXT;
		#if MODS_ALLOWED
		if (modsAllowed)
		{
			var customFile:String = file;
			if (library != null)
				customFile = '$library/$file';

			var modded:String = #if (sys && !windows) isJsonPath(customFile)
				? resolveCaseInsensitiveModFile(customFile) : modFolders(customFile) #else modFolders(customFile) #end;
			if (modded != null && FileSystem.exists(modded))
				return modded;
			#if sys
			var foundModFile:String = findModFile(customFile);
			if (foundModFile != null)
				return foundModFile;
			#end
		}
		#end

		if (library != null)
		{
			var libraryPath:String = getLibraryPath(file, library);
			#if (sys && !windows)
			if (isJsonPath(file))
				libraryPath = resolveCaseInsensitiveAssetId(libraryPath, type);
			#end
			return libraryPath;
		}

		if (currentLevel != null)
		{
			var levelPath:String = '';
			if (currentLevel != 'shared')
			{
				levelPath = getLibraryPathForce(file, 'week_assets', currentLevel);
				#if (sys && !windows)
				if (isJsonPath(file))
					levelPath = resolveCaseInsensitiveAssetId(levelPath, type);
				#end
				if (Assets.exists(levelPath, type))
					return levelPath;
			}
		}
		var sharedPath:String = getSharedPath(file);
		#if (sys && !windows)
		if (isJsonPath(file))
			sharedPath = resolveCaseInsensitiveAssetId(sharedPath, type);
		#end
		return sharedPath;
	}

	static public function getLibraryPath(file:String, library = "shared")
	{
		return if (library == "shared") getSharedPath(file); else getLibraryPathForce(file, library);
	}

	inline static function getLibraryPathForce(file:String, library:String, ?level:String)
	{
		if (level == null)
			level = library;
		var returnPath = '$library:assets/$level/$file';
		return trackedPath(returnPath);
	}

	inline public static function getSharedPath(file:String = '')
	{
		return trackedPath('assets/shared/$file');
	}

	inline static public function txt(key:String, ?library:String)
	{
		return getPath('data/$key.txt', TEXT, library);
	}

	inline static public function xml(key:String, ?library:String)
	{
		return getPath('data/$key.xml', TEXT, library);
	}

	inline static public function json(key:String, ?library:String)
	{
		return getPath('data/$key.json', TEXT, library);
	}

	inline static public function shaderFragment(key:String, ?library:String)
	{
		return getPath('shaders/$key.frag', TEXT, library);
	}

	inline static public function shaderVertex(key:String, ?library:String)
	{
		return getPath('shaders/$key.vert', TEXT, library);
	}

	inline static public function lua(key:String, ?library:String)
	{
		return getPath('$key.lua', TEXT, library);
	}

	#if sys
	static var DIRECT_IMAGE_EXTENSIONS:Array<String> = ['png', 'jpg', 'jpeg', 'webp'];
	static var DIRECT_SOUND_EXTENSIONS:Array<String> = ['ogg', 'mp3', 'wav'];

	static function normalizeDirectPath(key:String):Null<String>
	{
		if (key == null)
			return null;
		var path:String = key.trim().replace('\\', '/');
		if (path.length == 0)
			return null;
		while (path.indexOf('//') >= 0)
			path = path.split('//').join('/');
		if (path.startsWith('mods/') || path.startsWith('/') || (path.length > 1 && path.charAt(1) == ':'))
			return path;
		return null;
	}

	static function resolveDirectFile(key:String, extensions:Array<String>):Null<String>
	{
		var path:String = normalizeDirectPath(key);
		if (path == null)
			return null;
		var lower:String = path.toLowerCase();
		for (ext in extensions)
		{
			if (lower.endsWith('.' + ext))
				return FileSystem.exists(path) && !FileSystem.isDirectory(path) ? path : null;
		}
		for (ext in extensions)
		{
			var candidate:String = path + '.' + ext;
			if (FileSystem.exists(candidate) && !FileSystem.isDirectory(candidate))
				return candidate;
		}
		return null;
	}

	static function getDirectAtlasFile(key:String, extension:String):Null<String>
	{
		var imageFile:String = resolveDirectFile(key, DIRECT_IMAGE_EXTENSIONS);
		if (imageFile == null)
			return null;
		var atlasFile:String = haxe.io.Path.withoutExtension(imageFile) + extension;
		if (FileSystem.exists(atlasFile) && !FileSystem.isDirectory(atlasFile))
			return atlasFile;
		return null;
	}
	#end

	static public var VIDEO_EXTENSIONS:Array<String> = ['mp4', 'webm', 'mov', 'mkv', 'm4v', 'avi'];

	static function hasVideoExtension(name:String):Bool
	{
		if (name == null)
			return false;
		var lower:String = name.toLowerCase();
		for (ext in VIDEO_EXTENSIONS)
			if (lower.endsWith('.' + ext))
				return true;
		return false;
	}

	/**
	 * Finds a video in the loaded mod, global mods, `mods/videos/`,
	 * `assets/shared/videos/` or `assets/videos/`.
	 *
	 * The name may include an extension or omit it, and may still carry a
	 * `videos/`, `assets/videos/` or `mods/` prefix copied from another engine.
	 * Returns `null` when no matching file exists.
	 */
	static public function resolveVideo(key:String):Null<String>
	{
		if (key == null)
			return null;

		var raw:String = key.trim();
		if (raw.length >= 2
			&& ((raw.startsWith('"') && raw.endsWith('"')) || (raw.startsWith("'") && raw.endsWith("'"))))
			raw = raw.substr(1, raw.length - 2).trim();
		if (raw.length == 0)
			return null;

		#if sys
		if (FileSystem.exists(raw) && !FileSystem.isDirectory(raw))
			return trackedPath(raw);
		#end

		var name:String = raw.replace('\\', '/');
		if (name.startsWith('mods/'))
		{
			#if sys
			if (FileSystem.exists(name) && !FileSystem.isDirectory(name))
				return trackedPath(name);
			#end
		}

		while (name.startsWith('./'))
			name = name.substr(2);

		if (name.startsWith('assets/shared/videos/'))
			name = name.substr('assets/shared/videos/'.length);
		else if (name.startsWith('assets/videos/'))
			name = name.substr('assets/videos/'.length);
		else if (name.startsWith('videos/'))
			name = name.substr('videos/'.length);

		if (name.length == 0)
			return null;

		#if sys
		if (FileSystem.exists(name) && !FileSystem.isDirectory(name))
			return trackedPath(name);
		#end

		var candidates:Array<String> = [];
		if (hasVideoExtension(name))
			candidates.push(name);
		else
		{
			for (ext in VIDEO_EXTENSIONS)
				candidates.push(name + '.' + ext);
		}

		for (candidate in candidates)
		{
			var relative:String = 'videos/' + candidate;

			#if (sys && !windows)
			var insensitive:String = resolveCaseInsensitiveModFile(relative);
			if (insensitive != null && !FileSystem.isDirectory(insensitive))
				return trackedPath(insensitive);
			#end

			#if MODS_ALLOWED
			var modded:String = modFolders(relative);
			if (FileSystem.exists(modded) && !FileSystem.isDirectory(modded))
				return trackedPath(modded);

			#if sys
			// Last resort for charts whose mod folder is not the current one:
			// look through every mod folder for videos/<name>.
			var modsRoot:String = mods();
			if (FileSystem.exists(modsRoot) && FileSystem.isDirectory(modsRoot))
			{
				var folders:Array<String>;
				try
				{
					folders = FileSystem.readDirectory(modsRoot);
				}
				catch (e:Dynamic)
				{
					folders = [];
				}
				for (modFolder in folders)
				{
					var candidatePath:String = mods(modFolder + '/' + relative);
					if (FileSystem.exists(candidatePath) && !FileSystem.isDirectory(candidatePath))
						return trackedPath(candidatePath);
				}
			}
			#end
			#end

			var assetPath:String = 'assets/videos/' + candidate;
			#if sys
			if (FileSystem.exists(assetPath) && !FileSystem.isDirectory(assetPath))
				return trackedPath(assetPath);
			#end

			#if (sys && !windows)
			var fsAsset:String = resolveCaseInsensitiveChild('assets', 'videos/' + candidate);
			if (fsAsset != null && !FileSystem.isDirectory(fsAsset))
				return trackedPath(fsAsset);
			#end

			if (Assets.exists(assetPath))
				return trackedPath(assetPath);

			#if (sys && !windows)
			var matchedAsset:String = resolveCaseInsensitiveAssetId(assetPath, AssetType.BINARY);
			if (Assets.exists(matchedAsset))
				return trackedPath(matchedAsset);
			#end
		}

		return null;
	}

	static public function video(key:String)
	{
		var resolved:String = resolveVideo(key);
		if (resolved != null)
			return resolved;

		var fallback:String = key == null ? '' : key.trim();
		return trackedPath(hasVideoExtension(fallback) ? 'assets/videos/$fallback' : 'assets/videos/$fallback.$VIDEO_EXT');
	}

	static public function sound(key:String, ?library:String, ?threadLoad:Bool):Sound
	{
		var sound:Sound = returnSound('sounds', key, library, threadLoad);
		return sound;
	}

	inline static public function soundRandom(key:String, min:Int, max:Int, ?library:String)
	{
		return sound(key + FlxG.random.int(min, max), library);
	}

	inline static public function music(key:String, ?library:String, ?threadLoad:Bool):Sound
	{
		var file:Sound = returnSound('music', key, library, threadLoad);
		return file;
	}

	inline static public function songPath(song:String, ?postfix:String):String
	{
		var separator:Int = song.lastIndexOf('/');
		var key:String = separator >= 0
			? '${formatToSongPath(song.substr(0, separator))}/${song.substr(separator + 1)}'
			: formatToSongPath(song);
		if (postfix != null && postfix.length > 0)
			key += '-' + postfix;

		#if MODS_ALLOWED
		var file:String = modsSounds('songs/', key);

		if (FileSystem.exists(file))
		{
			return file;
		}
		#end

		return 'assets/songs/$key.$SOUND_EXT';
	}

	inline static public function voices(song:String, postfix:String = null):Any
	{
		var songKey:String = '${formatToSongPath(song)}/Voices';
		if (postfix != null)
			songKey += '-' + postfix;

		var voices = returnSound(null, songKey, 'songs');
		return voices;
	}

	inline static public function inst(song:String):Any
	{
		var songKey:String = '${formatToSongPath(song)}/Inst';
		var inst = returnSound(null, songKey, 'songs');
		return inst;
	}

	static public function image(key:String, ?library:String = null, ?allowGPU:Bool = true, disposeOnUpload:Bool = false):FlxGraphic
	{
		var bitmap:BitmapData = null;
		var file:String = null;

		#if sys
		// Mod scripts (UMM character folders) pass paths like
		// "mods/multiplayer/characters/<name>/healthicon-small".
		var directImage:String = resolveDirectFile(key, DIRECT_IMAGE_EXTENSIONS);
		if (directImage != null)
		{
			final directCached:FlxGraphic = getCachedGraphic(directImage);
			if (directCached != null)
			{
				Cache.trackLocalAsset(directImage);
				return directCached;
			}
			final directBitmap:BitmapData = BitmapData.fromFile(directImage, disposeOnUpload);
			if (directBitmap != null)
				return cacheBitmap(directImage, directBitmap, allowGPU);
		}
		#end

		#if MODS_ALLOWED
		file = modsImages(key);

		final modCached:FlxGraphic = getCachedGraphic(file);
		if (modCached != null)
		{
			Cache.trackLocalAsset(file);
			return modCached;
		}
		else if (FileSystem.exists(file))
			bitmap = BitmapData.fromFile(file, disposeOnUpload);
		else
		#end
		{
			file = getPath('images/$key.png', IMAGE, library);
			final libCached:FlxGraphic = getCachedGraphic(file);
			if (libCached != null)
			{
				Cache.trackLocalAsset(file);
				return libCached;
			}
			else if (Assets.exists(file, IMAGE)) {
				bitmap = Assets.getBitmapData(file);
				bitmap.disposeOnUpload = disposeOnUpload;
			}
		}

		if (bitmap != null)
			return cacheBitmap(file, bitmap, allowGPU);

		#if MODS_ALLOWED
		if (bitmap == null)
		{
			for (ext in ['png', 'jpg', 'jpeg', 'webp'])
			{
				var foundFile:String = findModFile('images/$key.$ext');
				if (foundFile == null)
					continue;
				final foundBitmap:BitmapData = BitmapData.fromFile(foundFile, disposeOnUpload);
				if (foundBitmap != null)
					return cacheBitmap(foundFile, foundBitmap, allowGPU);
			}
		}
		#end

		var stack = haxe.CallStack.callStack();
		var fucker = (stack.length > 1) ? stack[1] : null;
		trace('oh no its returning null NOOOO ($file) -> $fucker');
		return null;
	}

	static public function imageEX(key:String, ?library:String = null, ?allowGPU:Bool = true, disposeOnUpload:Bool = false):FlxGraphic
	{
		var bitmap:BitmapData = null;
		var file:String = null;

		#if MODS_ALLOWED
		file = modsExImages(key);

		final modCached:FlxGraphic = getCachedGraphic(file);
		if (modCached != null)
		{
			Cache.trackLocalAsset(file);
			return modCached;
		}
		else if (FileSystem.exists(file))
			bitmap = BitmapData.fromFile(file, disposeOnUpload);
		else
		#end
		{
			file = getPath('images/$key.png', IMAGE, library);
			final libCached:FlxGraphic = getCachedGraphic(file);
			if (libCached != null)
			{
				Cache.trackLocalAsset(file);
				return libCached;
			}
			else if (Assets.exists(file, IMAGE)) {
				bitmap = Assets.getBitmapData(file);
				bitmap.disposeOnUpload = disposeOnUpload;
			}
		}

		if (bitmap != null)
			return cacheBitmap(file, bitmap, allowGPU);

		trace('oh no its returning null NOOOO ($file)');
		return null;
	}

	static public function imageWithOriginalPixels(key:String):BitmapData
	{
		#if MODS_ALLOWED
		var file = modsImages(key);
		if (FileSystem.exists(file))
			return BitmapData.fromImage(ImageCompression.keepOriginal(lime.graphics.Image.fromFile(file)));
		#end
		var image = lime.utils.Assets.getImage(getPath('images/$key.png', IMAGE), false);
		return BitmapData.fromImage(ImageCompression.keepOriginal(image));
	}

	static var bitmapMutex:Mutex = new Mutex();
	static public function cacheBitmap(file:String, ?bitmap:BitmapData = null, ?allowGPU:Bool = true, ?threadLoad:Bool = false)
	{
		if (bitmap == null)
		{
			#if MODS_ALLOWED
			if (FileSystem.exists(file))
				bitmap = BitmapData.fromFile(file);
			else
			#end
			{
				if (Assets.exists(file, IMAGE))
					bitmap = Assets.getBitmapData(file);
			}

			if (bitmap == null)
				return null;
		}
		DeepDebugTracker.recordResolved(file);

		var thread:Bool = false;
		if (threadLoad != null) thread = threadLoad;

		Cache.trackLocalAsset(file);
		
		if (allowGPU && ClientPrefs.data.cacheOnGPU && !thread)
			bitmap.disposeOnUpload = true;

		// A destroyed FlxGraphic left under this key makes fromBitmapData return
		// the dead entry (null bitmap) instead of creating a fresh graphic.
		if (file != null)
		{
			try
			{
				var existingGraphic:FlxGraphic = null;
				if (FlxG.bitmap != null)
				{
					final bitmapCache:Map<String, FlxGraphic> = @:privateAccess FlxG.bitmap._cache;
					existingGraphic = bitmapCache.get(file);
				}
				if (existingGraphic != null && (existingGraphic.isDestroyed || existingGraphic.bitmap == null))
				{
					final bitmapCache:Map<String, FlxGraphic> = @:privateAccess FlxG.bitmap._cache;
					bitmapCache.remove(file);
					Cache.currentTrackedAssets.remove(file);
					Cache.pruneDestroyedFrames();
				}
			}
			catch (e:Dynamic) {}
		}
		var newGraphic:FlxGraphic = FlxGraphic.fromBitmapData(bitmap, false, file);
		if (newGraphic != null && (newGraphic.isDestroyed || newGraphic.bitmap == null))
		{
			if (file != null)
			{
				try
				{
					if (FlxG.bitmap != null)
					{
						final bitmapCache:Map<String, FlxGraphic> = @:privateAccess FlxG.bitmap._cache;
						bitmapCache.remove(file);
					}
				}
				catch (e:Dynamic) {}
			}
			newGraphic = FlxGraphic.fromBitmapData(bitmap, true, file);
		}
		if (newGraphic == null)
			return null;
		newGraphic.persist = true;
		newGraphic.destroyOnNoUse = false;
		newGraphic.bitmap.getTexture(FlxG.stage.context3D);
		if (thread) bitmapMutex.acquire();
			Cache.currentTrackedAssets.set(file, newGraphic);
			
		if (thread) bitmapMutex.release();
		
		return newGraphic;
	}

	static public function cacheBitmapPBO(file:String, bitmap:BitmapData,
		?onPBODeleted:Void->Void = null, ?sliceSize:Int = 512)
	{
		DeepDebugTracker.recordResolved(file);
		Cache.trackLocalAsset(file);
		var newGraphic:FlxGraphic = FlxGraphic.fromBitmapData(bitmap, false, file);
		newGraphic.persist = true;
		newGraphic.destroyOnNoUse = false;
		newGraphic.bitmap.getTextureAsync(FlxG.stage.context3D, function(tex) {
			if (onPBODeleted != null) onPBODeleted();
		}, sliceSize);
		Cache.currentTrackedAssets.set(file, newGraphic);
		
		return newGraphic;
	}

	static public function getMultiImage(key:String, ?library:String = null, ?allowGPU:Bool = true):FlxAtlasFrames
	{
		var frames = new FlxAtlasFrames(null);
		var paths = new Map<String, Bool>();
		var root = getPath('images/' + key, null, library);
		var prefix = root + '/';
		for (file in CoolUtil.readDirectoryRecursive(root))
		{
			if (!file.endsWith('.png')) continue;
			if (file.startsWith(prefix)) file = file.substr(prefix.length);
			var name = file.substr(0, file.length - 4);
			if (paths.exists(name)) continue;
			paths.set(name, true);

			var graphic = image(key + '/' + name, library, allowGPU);
			if (graphic == null) continue;
			var frame = @:privateAccess new FlxFrame(graphic);
			frame.name = name;
			frame.frame = FlxRect.get(0, 0, graphic.width, graphic.height);
			frame.sourceSize.set(graphic.width, graphic.height);
			frames.pushFrame(frame);
		}
		return frames;
	}

	static public function getTextFromFile(key:String, ?ignoreMods:Bool = false):String
	{
		#if sys
		#if MODS_ALLOWED
		if (!ignoreMods && FileSystem.exists(modFolders(key)))
			return File.getContent(modFolders(key));
		#end

		if (FileSystem.exists(getSharedPath(key)))
			return File.getContent(getSharedPath(key));

		if (currentLevel != null)
		{
			var levelPath:String = '';
			if (currentLevel != 'shared')
			{
				levelPath = getLibraryPathForce(key, 'week_assets', currentLevel);
				if (FileSystem.exists(levelPath))
					return File.getContent(levelPath);
			}
		}
		#end
		var path:String = getPath(key, TEXT);
		if (Assets.exists(path, TEXT))
			return Assets.getText(path);
		return null;
	}

	inline static public function font(key:String)
	{
		#if MODS_ALLOWED
		var file:String = modsFont(key);
		if (FileSystem.exists(file))
		{
			return file;
		}
		#end
		return trackedPath('assets/fonts/$key');
	}

	public static function fileExists(key:String, type:AssetType, ?ignoreMods:Bool = false, ?library:String = null)
	{
		if (type == null)
			type = TEXT;
		#if MODS_ALLOWED
		if (!ignoreMods)
		{
			for (mod in Mods.getGlobalMods())
				if (FileSystem.exists(mods('$mod/$key')))
					return true;

			if (FileSystem.exists(mods(Mods.currentModDirectory + '/' + key)) || FileSystem.exists(mods(key)))
				return true;

			if (FileSystem.exists(mods('$key')))
				return true;
			if (findModFile(key) != null)
				return true;
			if (FileSystem.exists('assets/shared/' + key))
				return true;
		}
		#end

		if (Assets.exists(getPath(key, type, library, false)))
		{
			return true;
		}
		return false;
	}

	static function stripBom(content:String):String
	{
		if (content != null && content.length > 0 && content.charCodeAt(0) == 0xFEFF)
			return content.substr(1);
		return content;
	}

	static function findModFile(relPath:String):Null<String>
	{
		#if MODS_ALLOWED
		if (relPath == null)
			return null;
		if (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
		{
			var current:String = mods(Mods.currentModDirectory + '/' + relPath);
			if (FileSystem.exists(current) && !FileSystem.isDirectory(current))
				return trackedPath(current);
		}
		for (mod in Mods.getGlobalMods())
		{
			var global:String = mods(mod + '/' + relPath);
			if (FileSystem.exists(global) && !FileSystem.isDirectory(global))
				return trackedPath(global);
		}
		try
		{
			for (mod in Mods.parseList().enabled)
			{
				if (mod == Mods.currentModDirectory || Mods.getGlobalMods().contains(mod))
					continue;
				var candidate:String = mods(mod + '/' + relPath);
				if (FileSystem.exists(candidate) && !FileSystem.isDirectory(candidate))
					return trackedPath(candidate);
			}
		}
		catch (e:Dynamic) {}
		var rootFile:String = mods(relPath);
		if (FileSystem.exists(rootFile) && !FileSystem.isDirectory(rootFile))
			return trackedPath(rootFile);
		#end
		return null;
	}

	static function readAtlasText(key:String, extension:String, ?library:String):Null<String>
	{
		#if MODS_ALLOWED
		var modFile:String = modFolders('images/$key.$extension');
		if (modFile != null && FileSystem.exists(modFile))
			return stripBom(File.getContent(modFile));
		var foundFile:String = findModFile('images/$key.$extension');
		if (foundFile != null)
			return stripBom(File.getContent(foundFile));
		#end
		var assetPath:String = getPath('images/$key.$extension', TEXT, library, false);
		if (Assets.exists(assetPath, TEXT))
			return stripBom(Assets.getText(assetPath));
		#if MODS_ALLOWED
		if (FileSystem.exists(assetPath))
			return stripBom(File.getContent(assetPath));
		#end
		return null;
	}

	static function normalizeSparrowXml(xmlContent:String):String
	{
		xmlContent = stripBom(xmlContent);
		if (xmlContent == null || xmlContent.indexOf('<SubTexture') < 0)
			return xmlContent;
		try
		{
			var xml = Xml.parse(xmlContent);
			var changed:Bool = false;
			var root = xml.firstElement();
			if (root != null)
			{
				for (node in root.elements())
				{
					if (node.nodeName != 'SubTexture')
						continue;
					if (!node.exists('width') && node.exists('w'))
					{
						node.set('width', node.get('w'));
						changed = true;
					}
					if (!node.exists('height') && node.exists('h'))
					{
						node.set('height', node.get('h'));
						changed = true;
					}
					if (!node.exists('x'))
					{
						node.set('x', '0');
						changed = true;
					}
					if (!node.exists('y'))
					{
						node.set('y', '0');
						changed = true;
					}
					final hasWidth:Bool = node.exists('width') || node.exists('w');
					final hasHeight:Bool = node.exists('height') || node.exists('h');
					if (!hasWidth || !hasHeight)
						continue;
					var width:String = node.exists('width') ? node.get('width') : node.get('w');
					var height:String = node.exists('height') ? node.get('height') : node.get('h');
					final hasFrameAttrs:Bool = node.exists('frameX') || node.exists('frameY') || node.exists('frameW') || node.exists('frameH');
					if (hasFrameAttrs)
					{
						if (!node.exists('frameX'))
						{
							node.set('frameX', '0');
							changed = true;
						}
						if (!node.exists('frameY'))
						{
							node.set('frameY', '0');
							changed = true;
						}
						if (!node.exists('frameWidth'))
						{
							node.set('frameWidth', node.exists('frameW') ? node.get('frameW') : width);
							changed = true;
						}
						if (!node.exists('frameHeight'))
						{
							node.set('frameHeight', node.exists('frameH') ? node.get('frameH') : height);
							changed = true;
						}
					}
					for (attr in ['x', 'y', 'width', 'height', 'frameX', 'frameY', 'frameWidth', 'frameHeight'])
					{
						if (!node.exists(attr))
							continue;
						var value:String = node.get(attr);
						var parsed = value == null ? null : Std.parseInt(value.trim());
						if (parsed == null)
						{
							node.set(attr, '0');
							changed = true;
						}
					}
				}
			}
			return changed ? xml.toString() : xmlContent;
		}
		catch (e:Dynamic)
		{
			return xmlContent;
		}
	}

	static function clearEmptyAtlasFrames(graphic:FlxGraphic):Void
	{
		if (graphic == null || graphic.isDestroyed)
			return;
		try
		{
			final atlases = graphic.getFramesCollections(FlxFrameCollectionType.ATLAS);
			if (atlases == null)
				return;
			var i:Int = 0;
			while (i < atlases.length)
			{
				final atlas:Dynamic = cast atlases[i];
				if (atlas != null && (atlas.frames == null || atlas.frames.length == 0))
					graphic.removeFrameCollection(atlas);
				else
					i++;
			}
		}
		catch (e:Dynamic) {}
	}

	static function fallbackImageFrames(imageLoaded:FlxGraphic):FlxAtlasFrames
	{
		if (imageLoaded == null || imageLoaded.isDestroyed)
			return new FlxAtlasFrames(null);
		clearEmptyAtlasFrames(imageLoaded);
		final frames = new FlxAtlasFrames(imageLoaded);
		try
		{
			final width:Float = imageLoaded.width;
			final height:Float = imageLoaded.height;
			if (width > 0 && height > 0)
				frames.addAtlasFrame(FlxRect.get(0, 0, width, height), FlxPoint.get(width, height), FlxPoint.get(0, 0));
		}
		catch (e:Dynamic) {}
		return frames;
	}

	static public function getAtlas(key:String, ?library:String = null, ?allowGPU:Bool = true):FlxAtlasFrames
	{
		#if sys
		if (resolveDirectFile(key, DIRECT_IMAGE_EXTENSIONS) != null)
			return getSparrowAtlas(key, library, allowGPU);
		#end
		var imageLoaded:FlxGraphic = image(key, library, allowGPU);
		if (imageLoaded == null)
			return new FlxAtlasFrames(null);

		clearEmptyAtlasFrames(imageLoaded);
		var xmlContent:String = readAtlasText(key, 'xml', library);
		if (xmlContent != null)
		{
			try
			{
				clearEmptyAtlasFrames(imageLoaded);
				return FlxAtlasFrames.fromSparrow(imageLoaded, normalizeSparrowXml(xmlContent));
			}
			catch (e:Dynamic)
			{
				trace('Failed to load sparrow atlas "$key": $e');
				clearEmptyAtlasFrames(imageLoaded);
			}
		}
		var jsonContent:String = readAtlasText(key, 'json', library);
		if (jsonContent != null)
		{
			try
			{
				clearEmptyAtlasFrames(imageLoaded);
				return FlxAtlasFrames.fromTexturePackerJson(imageLoaded, jsonContent);
			}
			catch (e:Dynamic)
			{
				trace('Failed to load texture packer atlas "$key": $e');
				clearEmptyAtlasFrames(imageLoaded);
			}
		}
		var packerFrames:FlxAtlasFrames = getPackerAtlas(key, library, allowGPU);
		if (packerFrames != null && packerFrames.numFrames > 0)
			return packerFrames;
		return fallbackImageFrames(imageLoaded);
	}

	static public function getMultiAtlas(keys:Array<String>, ?parentFolder:String = null, ?allowGPU:Bool = true):FlxAtlasFrames
	{
		var parentFrames:FlxAtlasFrames = Paths.getAtlas(keys[0].trim());
		if (keys.length > 1)
		{
			var original:FlxAtlasFrames = parentFrames;
			parentFrames = new FlxAtlasFrames(parentFrames.parent);
			parentFrames.addAtlas(original, true);
			for (i in 1...keys.length)
			{
				var extraFrames:FlxAtlasFrames = Paths.getAtlas(keys[i].trim(), parentFolder, allowGPU);
				if (extraFrames != null)
					parentFrames.addAtlas(extraFrames, true);
			}
		}
		return parentFrames;
	}

	static public function getSparrowAtlas(key:String, ?library:String = null, ?allowGPU:Bool = true):FlxAtlasFrames
	{
		var imageLoaded:FlxGraphic = image(key, library, allowGPU);
		if (imageLoaded == null)
			return new FlxAtlasFrames(null);
		clearEmptyAtlasFrames(imageLoaded);
		#if sys
		var directImage:String = resolveDirectFile(key, DIRECT_IMAGE_EXTENSIONS);
		if (directImage != null)
		{
			var xmlFile:String = getDirectAtlasFile(key, '.xml');
			if (xmlFile != null)
			{
				try
				{
					clearEmptyAtlasFrames(imageLoaded);
					return FlxAtlasFrames.fromSparrow(imageLoaded, normalizeSparrowXml(File.getContent(xmlFile)));
				}
				catch (e:Dynamic)
				{
					trace('Failed to load direct sparrow atlas "$key": $e');
					clearEmptyAtlasFrames(imageLoaded);
				}
			}
			var jsonFile:String = getDirectAtlasFile(key, '.json');
			if (jsonFile != null)
			{
				try
				{
					clearEmptyAtlasFrames(imageLoaded);
					return FlxAtlasFrames.fromTexturePackerJson(imageLoaded, File.getContent(jsonFile));
				}
				catch (e:Dynamic)
				{
					trace('Failed to load direct texture packer atlas "$key": $e');
					clearEmptyAtlasFrames(imageLoaded);
				}
			}
			return fallbackImageFrames(imageLoaded);
		}
		#end
		var xmlContent:String = readAtlasText(key, 'xml', library);
		if (xmlContent != null)
		{
			try
			{
				clearEmptyAtlasFrames(imageLoaded);
				return FlxAtlasFrames.fromSparrow(imageLoaded, normalizeSparrowXml(xmlContent));
			}
			catch (e:Dynamic)
			{
				trace('Failed to load sparrow atlas "$key": $e');
				clearEmptyAtlasFrames(imageLoaded);
			}
		}
		var jsonContent:String = readAtlasText(key, 'json', library);
		if (jsonContent != null)
		{
			try
			{
				clearEmptyAtlasFrames(imageLoaded);
				return FlxAtlasFrames.fromTexturePackerJson(imageLoaded, jsonContent);
			}
			catch (e:Dynamic)
			{
				trace('Failed to load texture packer atlas "$key": $e');
				clearEmptyAtlasFrames(imageLoaded);
			}
		}
		if (xmlContent == null && jsonContent == null)
		{
			var txtContent:String = readAtlasText(key, 'txt', library);
			if (txtContent != null)
			{
				try
				{
					clearEmptyAtlasFrames(imageLoaded);
					return FlxAtlasFrames.fromSpriteSheetPacker(imageLoaded, txtContent);
				}
				catch (e:Dynamic)
				{
					clearEmptyAtlasFrames(imageLoaded);
				}
			}
		}
		return fallbackImageFrames(imageLoaded);
	}

	static public function getPackerAtlas(key:String, ?library:String = null, ?allowGPU:Bool = true):FlxAtlasFrames
	{
		var imageLoaded:FlxGraphic = image(key, library, allowGPU);
		if (imageLoaded == null)
			return new FlxAtlasFrames(null);
		clearEmptyAtlasFrames(imageLoaded);
		#if sys
		if (resolveDirectFile(key, DIRECT_IMAGE_EXTENSIONS) != null)
		{
			var txtFile:String = getDirectAtlasFile(key, '.txt');
			if (txtFile != null)
			{
				try
				{
					clearEmptyAtlasFrames(imageLoaded);
					return FlxAtlasFrames.fromSpriteSheetPacker(imageLoaded, File.getContent(txtFile));
				}
				catch (e:Dynamic)
				{
					clearEmptyAtlasFrames(imageLoaded);
				}
			}
			return fallbackImageFrames(imageLoaded);
		}
		#end
		var txtContent:String = null;
		#if MODS_ALLOWED
		var txt:String = modsTxt(key);
		if (FileSystem.exists(txt))
			txtContent = File.getContent(txt);
		if (txtContent == null)
		{
			var foundFile:String = findModFile('images/$key.txt');
			if (foundFile != null)
				txtContent = File.getContent(foundFile);
		}
		#end
		if (txtContent == null)
		{
			var txtPath:String = getPath('images/$key.txt', TEXT, library, false);
			if (Assets.exists(txtPath, TEXT))
				txtContent = Assets.getText(txtPath);
			#if sys
			else if (FileSystem.exists(txtPath))
				txtContent = File.getContent(txtPath);
			#end
		}
		if (txtContent != null)
		{
			try
			{
				clearEmptyAtlasFrames(imageLoaded);
				return FlxAtlasFrames.fromSpriteSheetPacker(imageLoaded, txtContent);
			}
			catch (e:Dynamic)
			{
				trace('Failed to load packer atlas "$key": $e');
				clearEmptyAtlasFrames(imageLoaded);
			}
		}
		return fallbackImageFrames(imageLoaded);
	}

	inline static public function getAsepriteAtlas(key:String, ?library:String = null, ?allowGPU:Bool = true):FlxAtlasFrames
	{
		var imageLoaded:FlxGraphic = image(key, library, allowGPU);
		if (imageLoaded == null)
			return new FlxAtlasFrames(null);
		clearEmptyAtlasFrames(imageLoaded);
		var jsonContent:String = readAtlasText(key, 'json', library);
		if (jsonContent != null)
		{
			try
			{
				clearEmptyAtlasFrames(imageLoaded);
				return FlxAtlasFrames.fromTexturePackerJson(imageLoaded, jsonContent);
			}
			catch (e:Dynamic)
			{
				trace('Failed to load aseprite atlas "$key": $e');
				clearEmptyAtlasFrames(imageLoaded);
			}
		}
		return fallbackImageFrames(imageLoaded);
	}

	inline static public function formatToSongPath(path:String)
	{
		var invalidChars = ~/[~&\\;:<>#]/;
		var hideChars = ~/[.,'"%?!]/; // '

		var path = invalidChars.split(path.replace(' ', '-')).join("-");
		return hideChars.split(path).join("").toLowerCase();
	}

	
	static var soundMutex:Mutex = new Mutex();
	static var songSoundIds:Map<String, String> = [];

	static function trackSongSound(key:String, assetId:String):Void
	{
		soundMutex.acquire();
		if (Cache.currentTrackedSounds.exists(key))
			songSoundIds.set(key, assetId);
		soundMutex.release();
	}
	public static function returnSound(path:Null<String>, key:String, ?library:String, ?threadLoad:Bool = false, ?extraLoad:Bool = false)
	{
		#if sys
		var directSound:String = resolveDirectFile(key, DIRECT_SOUND_EXTENSIONS);
		if (directSound != null)
		{
			if (!Cache.currentTrackedSounds.exists(directSound))
			{
				try
				{
					final directTrack:Sound = Sound.fromFile(directSound);
					if (directTrack != null)
						Cache.currentTrackedSounds.set(directSound, directTrack);
				}
				catch (e:Dynamic)
				{
					trace('Could not load sound "$directSound": $e');
				}
			}
			if (Cache.currentTrackedSounds.exists(directSound))
			{
				if (library == 'songs')
					trackSongSound(directSound, directSound);
				Cache.trackLocalAsset(directSound);
				return Cache.currentTrackedSounds.get(directSound);
			}
		}
		#end

		#if MODS_ALLOWED
		var modLibPath:String = '';
		if (library != null)
			modLibPath = '$library/';
		if (path != null)
			modLibPath += '$path/';

		var file:String = '';
		
		if (!extraLoad)
		    file = modsSounds(modLibPath, key);
		else
		    file = modFolders(path);

		if (FileSystem.exists(file))
		{
			if (!Cache.currentTrackedSounds.exists(file))
			{
				var sound = Sound.fromFile(file);
				if (threadLoad) soundMutex.acquire();
				Cache.currentTrackedSounds.set(file, sound);
				if (threadLoad) soundMutex.release();
			}
			if (library == 'songs')
				trackSongSound(file, file);
			// currentTrackedSounds is keyed by the resolved mod file path. Track
			// that same key so clearStoredMemory() does not evict and decode the
			// song again on every state restart.
			Cache.trackLocalAsset(file);
			return Cache.currentTrackedSounds.get(file);
		}
		#end

		// I hate this so god damn much
		var gottenPath:String = '$key.$SOUND_EXT';
		if (path != null)
			gottenPath = '$path/$gottenPath';
		final assetPath = getPath(gottenPath, SOUND, library);
		gottenPath = assetPath.substring(assetPath.indexOf(':') + 1);
		final retKey = path == 'songs' ? 'songs:$assetPath' : assetPath;
		if (!Cache.currentTrackedSounds.exists(gottenPath))
		{
			if (Assets.exists(retKey, SOUND)) {
				var sound:Sound = Assets.getSound(retKey);
				if (threadLoad) soundMutex.acquire();
				Cache.currentTrackedSounds.set(gottenPath, sound);
				if (threadLoad) soundMutex.release();
			}
		}
		if (library == 'songs')
			trackSongSound(gottenPath, retKey);
		Cache.trackLocalAsset(gottenPath);
		return Cache.currentTrackedSounds.get(gottenPath);
	}

	#if MODS_ALLOWED
	inline static public function mods(key:String = '')
	{
		var result:String = #if mobile Sys.getCwd() + #end 'mods/' + key;
		if (DeepDebugTracker.active && key.length > 0 && FileSystem.exists(result))
			DeepDebugTracker.recordResolved(result);
		return result;
	}

	inline static public function modsFont(key:String)
	{
		return modFolders('fonts/' + key);
	}

	inline static public function modsJson(key:String)
	{
		var relativePath:String = 'data/' + key + '.json';
		#if (sys && !windows)
		var resolved:String = resolveCaseInsensitiveModFile(relativePath);
		if (resolved != null)
			return resolved;
		#end
		return modFolders(relativePath);
	}

	inline static public function modsVideo(key:String)
	{
		return modFolders('videos/' + key + '.' + VIDEO_EXT);
	}

	inline static public function modsSounds(path:String, key:String)
	{

		return modFolders(path + key + '.' + SOUND_EXT);
	}

	inline static public function modsImages(key:String)
	{
		return modFolders('images/' + key + '.png');
	}

	inline static public function modsExImages(key:String)
	{
		return modFolders(key + '.png');
	}

	inline static public function modsXml(key:String)
	{
		return modFolders('images/' + key + '.xml');
	}

	inline static public function modsTxt(key:String)
	{
		return modFolders('images/' + key + '.txt');
	}

	inline static public function modsImagesJson(key:String)
	{
		return modFolders('images/' + key + '.json');
	}

	static public function modFolders(key:String)
	{
		if (Mods.currentModDirectory != null && Mods.currentModDirectory.length > 0)
		{
			var fileToCheck:String = mods(Mods.currentModDirectory + '/' + key);
			if (FileSystem.exists(fileToCheck))
			{
				return trackedPath(fileToCheck);
			}
		} //检测当前mods有没有这个文件

		for (mod in Mods.getGlobalMods())
		{
			var fileToCheck:String = mods(mod + '/' + key);
			if (FileSystem.exists(fileToCheck))
				return trackedPath(fileToCheck);
		} //检测全部mods有没有这个文件

		var fileToCheck:String = mods(key);
		if (FileSystem.exists(fileToCheck))
		{
			return trackedPath(fileToCheck);
		} //检测mod的根目录有没有这个文件（列如mods/images）

		return trackedPath(#if mobile Sys.getCwd() + #end 'assets/shared/' + key);
	}

	static public function modCachePath(modPath:String, key:String)
	{
		if (modPath != '') modPath = modPath + '/';
		var fileToCheck:String = mods(modPath + key);
		if (FileSystem.exists(fileToCheck))
			return fileToCheck;

		for (mod in Mods.getGlobalMods())
		{
			var fileToCheck:String = mods(mod + '/' + key);
			if (FileSystem.exists(fileToCheck))
				return fileToCheck;
		}

		return #if mobile Sys.getCwd() + #end 'assets/shared/' + key;
	}
	#end

	#if flxanimate
	public static function loadAnimateAtlas(spr:FlxAnimate, folderOrImg:Dynamic, spriteJson:Dynamic = null, animationJson:Dynamic = null)
	{
		var changedAnimJson = false;
		var changedAtlasJson = false;
		var changedImage = false;

		if (spriteJson != null)
		{
			changedAtlasJson = true;
			spriteJson = File.getContent(spriteJson);
		}

		if (animationJson != null)
		{
			changedAnimJson = true;
			animationJson = File.getContent(animationJson);
		}

		// is folder or image path
		if (Std.isOfType(folderOrImg, String))
		{
			var originalPath:String = folderOrImg;
			for (i in 0...10)
			{
				var st:String = '$i';
				if (i == 0)
					st = '';

				if (!changedAtlasJson)
				{
					spriteJson = getTextFromFile('images/$originalPath/spritemap$st.json');
					if (spriteJson != null)
					{
						// trace('found Sprite Json');
						changedImage = true;
						changedAtlasJson = true;
						folderOrImg = Paths.image('$originalPath/spritemap$st');
						break;
					}
				}
				else if (Paths.fileExists('images/$originalPath/spritemap$st.png', IMAGE))
				{
					// trace('found Sprite PNG');
					changedImage = true;
					folderOrImg = Paths.image('$originalPath/spritemap$st');
					break;
				}
			}

			if (!changedImage)
			{
				// trace('Changing folderOrImg to FlxGraphic');
				changedImage = true;
				folderOrImg = Paths.image(originalPath);
			}

			if (!changedAnimJson)
			{
				// trace('found Animation Json');
				changedAnimJson = true;
				animationJson = getTextFromFile('images/$originalPath/Animation.json');
			}
		}

		spr.loadAtlasEx(folderOrImg, spriteJson, animationJson);
	}
	#end
}
