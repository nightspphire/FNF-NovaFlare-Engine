package general.objects;

#if (VIDEOS_ALLOWED && hxvlc)
import haxe.io.Bytes;
import haxe.io.BytesData;
import lime.app.Event;
import lime.utils.UInt8Array;
import openfl.Lib;
import openfl.display.BitmapData;
import hxvlc.openfl.textures.VideoTexture;

/**
 * Compatibility shim for Psych 0.7.x scripts written against hxCodec's
 * `FlxVideo.onTextureSetup`. The hxvlc-backed hxCodec wrapper exposes
 * `onFormatSetup` instead, so mirror it under the old name.
 *
 * hxvlc's VideoFix build only uploads decoded frames to a GPU VideoTexture and
 * silently drops them when the stage has no 3D context (or when the bitmap was
 * never made renderable, as with script-created videos that are only used as a
 * bitmapData source). This subclass forwards decoded frames itself so
 * `video.bitmapData` always contains the current frame.
 */
@:access(openfl.display.BitmapData)
class HxCodecVideoCompat extends hxcodec.flixel.FlxVideo
{
	public var onTextureSetup(default, null):Event<Void->Void> = new Event<Void->Void>();

	private var muted:Bool = false;
	private var volumeBeforeMute:Int = 100;
	private var frameListenerAttached:Bool = false;

	/** Compatibility with Psych 0.7.x hxCodec `FlxVideo.mute`. */
	public var mute(get, set):Bool;

	public function new(width:Float = 320, height:Float = 240, autoScale:Bool = true)
	{
		super(width, height, autoScale);
		if (Lib.current != null && Lib.current.stage != null && Lib.current.stage.context3D == null)
			hxvlc.openfl.VideoFix.useTexture = false;
		onFormatSetup.add(function():Void
		{
			ensureCpuBitmap();
			onTextureSetup.dispatch();
		});
		if (FlxG.signals != null && FlxG.signals.preUpdate != null)
		{
			FlxG.signals.preUpdate.add(onPreUpdate);
			frameListenerAttached = true;
		}
	}

	private function ensureCpuBitmap():Void
	{
		final bd:BitmapData = bitmapData;
		if (bd == null)
			return;
		var hasTexture:Bool = (@:privateAccess bd.__texture) != null;
		if (hasTexture || bd.image != null)
			return;

		var width:Int = Std.int(bd.width);
		var height:Int = Std.int(bd.height);
		final textureW:Float = @:privateAccess this.textureWidth;
		final textureH:Float = @:privateAccess this.textureHeight;
		if (textureW > 0)
			width = Std.int(textureW);
		if (textureH > 0)
			height = Std.int(textureH);
		if (width <= 0 || height <= 0)
			return;
		Reflect.setProperty(this, 'bitmapData', new BitmapData(width, height, true, 0));
	}

	private function onPreUpdate():Void
	{
		final bd:BitmapData = bitmapData;
		if (bd == null)
			return;
		final planes:BytesData = (@:privateAccess this.texturePlanes);
		if (planes == null)
			return;
		final bytes:Bytes = Bytes.ofData(planes);
		if (bytes == null || bytes.length < 4)
			return;
		var videoTexture:Dynamic = (@:privateAccess bd.__texture);
		if (videoTexture != null)
		{
			cast(videoTexture, VideoTexture).uploadFromTypedArray(UInt8Array.fromBytes(bytes));
			return;
		}
		if (bd.image != null && bytes.length >= bd.width * bd.height * 4)
			bd.setPixels(bd.rect, bytes);
	}

	private function detachFrameListener():Void
	{
		if (frameListenerAttached)
		{
			frameListenerAttached = false;
			if (FlxG.signals != null && FlxG.signals.preUpdate != null)
				FlxG.signals.preUpdate.remove(onPreUpdate);
		}
	}

	override public function dispose():Void
	{
		detachFrameListener();
		super.dispose();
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
