package general.objects;

#if (VIDEOS_ALLOWED && hxvlc)
import haxe.io.Bytes;
import haxe.io.BytesData;
import lime.app.Event;
import openfl.display.BitmapData;

/**
 * Compatibility shim for Psych 0.7.x scripts written against hxCodec's
 * `FlxVideo.onTextureSetup`. The hxvlc-backed hxCodec wrapper exposes
 * `onFormatSetup` instead, so mirror it under the old name.
 *
 * hxvlc's VideoFix build only uploads decoded frames to a GPU VideoTexture.
 * Scripts that copy `video.bitmapData` into a FlxSprite need a CPU-readable
 * bitmap, so this wrapper keeps a CPU mirror updated from the decoded planes.
 */
class HxCodecVideoCompat extends hxcodec.flixel.FlxVideo
{
	public var onTextureSetup(default, null):Event<Void->Void> = new Event<Void->Void>();

	private var muted:Bool = false;
	private var volumeBeforeMute:Int = 100;
	private var loopingVideo:Bool = false;

	/** Compatibility with Psych 0.7.x hxCodec `FlxVideo.mute`. */
	public var mute(get, set):Bool;

	public function new(width:Float = 320, height:Float = 240, autoScale:Bool = true)
	{
		super(width, height, autoScale);
		// Run before hxcodec's own end handler and mod listeners so looping
		// videos are not destroyed after their first loop.
		onEndReached.add(function():Void
		{
			onEndReachedCompat();
		}, false, 100);
		onFormatSetup.add(function():Void
		{
			ensureCpuBitmap();
			onTextureSetup.dispatch();
		});
		onDisplay.add(function():Void
		{
			syncCpuFrame();
		});
	}

	override public function play(path:String, ?repeat:Bool = false)
	{
		loopingVideo = repeat == true;
		super.play(path, repeat);
	}

	private function onEndReachedCompat():Void
	{
		if (!loopingVideo)
			return;
		position = 0;
		startPlay();
		onEndReached.cancel();
	}

	private function ensureCpuBitmap():Void
	{
		final current:BitmapData = bitmapData;
		if (current == null)
			return;
		if ((@:privateAccess current.__texture) == null && current.image != null)
			return; // already CPU-readable
		var width:Int = Std.int(current.width);
		var height:Int = Std.int(current.height);
		if (width <= 0 || height <= 0)
			return;
		final cpu:BitmapData = new BitmapData(width, height, true, 0);
		Reflect.setProperty(this, 'bitmapData', cpu);
	}

	private function syncCpuFrame():Void
	{
		final bd:BitmapData = bitmapData;
		if (bd == null || bd.image == null)
			return;
		final planes:BytesData = (@:privateAccess this.texturePlanes);
		if (planes == null)
			return;
		final bytes:Bytes = Bytes.ofData(planes);
		if (bytes == null || bytes.length < bd.width * bd.height * 4)
			return;
		try
		{
			bd.setPixels(bd.rect, bytes);
		}
		catch (_:Dynamic) {}
	}

	private function get_mute():Bool
	{
		return muted;
	}

	private function set_mute(value:Bool):Bool
	{
		final wantMute:Bool = value == true;
		if (wantMute == muted)
			return muted;

		if (wantMute)
		{
			volumeBeforeMute = volume;
			volume = 0;
		}
		else
		{
			volume = volumeBeforeMute > 0 ? volumeBeforeMute : 100;
		}
		muted = wantMute;
		return muted;
	}
}
#end
