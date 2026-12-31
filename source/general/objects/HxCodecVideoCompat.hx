package general.objects;

#if (VIDEOS_ALLOWED && hxvlc)
import lime.app.Event;

/**
 * Compatibility shim for Psych 0.7.x scripts written against hxCodec's
 * `FlxVideo.onTextureSetup`. The hxvlc-backed hxCodec wrapper exposes
 * `onFormatSetup` instead, so mirror it under the old name.
 */
class HxCodecVideoCompat extends hxcodec.flixel.FlxVideo
{
	public var onTextureSetup(default, null):Event<Void->Void> = new Event<Void->Void>();

	private var muted:Bool = false;
	private var volumeBeforeMute:Int = 100;

	/** Compatibility with Psych 0.7.x hxCodec `FlxVideo.mute`. */
	public var mute(get, set):Bool;

	public function new(width:Float = 320, height:Float = 240, autoScale:Bool = true)
	{
		super(width, height, autoScale);
		onFormatSetup.add(function():Void
		{
			onTextureSetup.dispatch();
		});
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
