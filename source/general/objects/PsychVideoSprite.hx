package general.objects;

#if hxvlc
import hxvlc.flixel.FlxVideoSprite;
import hxvlc.util.Location;

import flixel.FlxG;

/**
 * Compatibility wrapper around hxvlc's FlxVideoSprite that keeps the API
 * used by newer Psych/Twiddlefinger scripts (callbacks, restart, held videos).
 */
class PsychVideoSprite extends FlxVideoSprite
{
	public static var heldVideos:Array<PsychVideoSprite> = [];

	// Loading options
	public static final looping:String = ':input-repeat=65535';
	public static final muted:String = ':no-audio';

	public var destroyOnUse:Bool = false;

	var _heldVideoPath:Location = '';

	public function new(destroyOnUse = true)
	{
		super();
		heldVideos.push(this);

		this.destroyOnUse = destroyOnUse;
		if (destroyOnUse && bitmap != null)
			bitmap.onEndReached.add(function() destroy());

		FlxG.signals.preStateSwitch.addOnce(stopAndKill);
	}

	function stopAndKill()
	{
		if (bitmap == null)
			return;
		bitmap.pause();
		destroy();
	}

	public override function load(location:Location, ?options:Array<String>):Bool
	{
		var loaded:Bool = super.load(location, options);
		if (!loaded)
			return loaded;

		_heldVideoPath = location;

		if (FlxG.autoPause && bitmap != null)
		{
			// We handle focus ourselves so videos stay in sync with scripted pauses.
			if (FlxG.signals.focusGained.has(resume))
				FlxG.signals.focusGained.remove(resume);
			if (FlxG.signals.focusLost.has(pause))
				FlxG.signals.focusLost.remove(pause);

			if (!FlxG.signals.focusGained.has(bitmap.resume))
				FlxG.signals.focusGained.add(bitmap.resume);
			if (!FlxG.signals.focusLost.has(bitmap.pause))
				FlxG.signals.focusLost.add(bitmap.pause);
		}

		return loaded;
	}

	public override function pause()
	{
		super.pause();
		if (FlxG.autoPause && bitmap != null)
		{
			if (FlxG.signals.focusGained.has(bitmap.resume))
				FlxG.signals.focusGained.remove(bitmap.resume);
			if (FlxG.signals.focusLost.has(bitmap.pause))
				FlxG.signals.focusLost.remove(bitmap.pause);
		}
	}

	public override function resume()
	{
		super.resume();
		if (FlxG.autoPause && bitmap != null)
		{
			if (!FlxG.signals.focusGained.has(bitmap.resume))
				FlxG.signals.focusGained.add(bitmap.resume);
			if (!FlxG.signals.focusLost.has(bitmap.pause))
				FlxG.signals.focusLost.add(bitmap.pause);
		}
	}

	public function addCallback(vidCallBack:String, func:Void->Void)
	{
		if (func == null || bitmap == null)
			return;
		switch (vidCallBack)
		{
			case 'onEnd':
				bitmap.onEndReached.add(func);
			case 'onStart':
				bitmap.onOpening.add(func);
			case 'onFormat':
				bitmap.onFormatSetup.add(func);
		}
	}

	public override function destroy()
	{
		heldVideos.remove(this);
		super.destroy();
	}

	public function restart(?options:Array<String>)
	{
		load(_heldVideoPath, options == null ? [] : options);
		play();
	}

	@:noCompletion public static function globalPause()
	{
		for (i in heldVideos)
			i.pause();
	}

	@:noCompletion public static function globalResume()
	{
		for (i in heldVideos)
			i.resume();
	}

	public static function quickGen(data:VideoData)
	{
		var video = new PsychVideoSprite();
		final isMute = data.muted ? muted : '';
		final loops = data.loops ? looping : '';
		video.load(Paths.video(data.file), [isMute, loops]);
		return video;
	}
}
#end

typedef VideoData = {file:String, loops:Bool, muted:Bool}

enum abstract VidCallbacks(String) to String from String
{
	public var ONEND:String = 'onEnd';
	public var ONSTART:String = 'onStart';
	public var ONFORMAT:String = 'onFormat';
}
