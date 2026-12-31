package general.backend;

import sys.thread.Mutex;

import openfl.media.Sound;

import flixel.graphics.frames.FlxFramesCollection;
import flixel.graphics.frames.FlxFrame;
import flixel.graphics.FlxGraphic;
import flixel.animation.FlxAnimationController;

class Cache {
	static var localAssetsMutex:Mutex = new Mutex();

	public static function trackLocalAsset(key:String):Void
	{
		if (key == null)
			return;

		localAssetsMutex.acquire();
		if (!localTrackedAssets.contains(key))
			localTrackedAssets.push(key);
		localAssetsMutex.release();
	}

	public static function isLocalAsset(key:String):Bool
	{
		localAssetsMutex.acquire();
		var result:Bool = localTrackedAssets.contains(key);
		localAssetsMutex.release();
		return result;
	}

	public static function resetLocalAssets():Void
	{
		localAssetsMutex.acquire();
		// Keep the array identity: Paths.localTrackedAssets aliases this list.
		localTrackedAssets.splice(0, localTrackedAssets.length);
		localAssetsMutex.release();
	}

	public static function untrackLocalAsset(key:String):Void
	{
		localAssetsMutex.acquire();
		localTrackedAssets.remove(key);
		localAssetsMutex.release();
	}

    // define the locally tracked assets
	public static var localTrackedAssets:Array<String> = [];  //用于列举当前状态的所有资源（包括图形，声音）

    public static var currentTrackedAssets:Map<String, FlxGraphic> = []; //用于列举当前状态的所有图形资源

    public static var currentTrackedSounds:Map<String, Sound> = []; //用于列举当前状态的所有声音资源

	public static var currentTrackedFrames:Map<String, {graphic:FlxGraphic, frame:FlxFramesCollection}> = []; //用于列举当前状态的所有图形资源

	public static var currentTrackedAnims:Map<String, FlxAnimationController> = []; //用于列举当前状态的所有动画资源

    public static function excludeAsset(key:String)
	{
		if (!dumpExclusions.contains(key))
			dumpExclusions.push(key);
	}

	public static var dumpExclusions:Array<String> = [
		'assets/shared/music/freakyMenu.$Paths.SOUND_EXT',
		'assets/shared/music/breakfast.$Paths.SOUND_EXT',
		'assets/shared/music/tea-time.$Paths.SOUND_EXT',
		'assets/shared/music/tea-time-legacy.$Paths.SOUND_EXT',
	];

	public static function setFrame(key:String, data:{graphic:FlxGraphic, frame:FlxFramesCollection})
	{
		Cache.currentTrackedFrames.set(key, data);
	}

	public static function checkFrame(key:String):Bool
	{
		var data = currentTrackedFrames.get(key);
		if (data == null) return false;

		var parentGraphic:FlxGraphic = data.graphic != null ? data.graphic : (data.frame != null ? data.frame.parent : null);
		if (parentGraphic == null || parentGraphic.isDestroyed || parentGraphic.bitmap == null)
		{
			currentTrackedFrames.remove(key);
			return false;
		}

		if (data.graphic != null
			&& data.graphic.imageFrame != null 
			&& data.graphic.imageFrame.frames != null 
			&& data.graphic.imageFrame.frames.length > 0) {
			return true;
		}

		if (data.frame != null 
			&& data.frame.frames != null 
			&& data.frame.frames.length > 0) {
			return true;
		}

		currentTrackedFrames.remove(key);
		return false;
	}

	public static function getFrame(key:String):FlxFramesCollection
	{
		var data = currentTrackedFrames.get(key);
		if (data == null) return null;
		if (data.frame != null) {
			return data.frame;
		} else if (data.graphic != null) {
			return data.graphic.imageFrame;
		}
		return null;
	}

	public static function pruneDestroyedFrames():Void
	{
		if (currentTrackedFrames == null) return;
		final keys = [for (k in currentTrackedFrames.keys()) k];
		for (key in keys)
		{
			var data = currentTrackedFrames.get(key);
			if (data == null)
			{
				currentTrackedFrames.remove(key);
				continue;
			}
			var parentGraphic:FlxGraphic = data.graphic != null ? data.graphic : (data.frame != null ? data.frame.parent : null);
			if (parentGraphic == null || parentGraphic.isDestroyed || parentGraphic.bitmap == null)
				currentTrackedFrames.remove(key);
		}
	}
}
