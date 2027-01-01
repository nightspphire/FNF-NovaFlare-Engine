package general.backend;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxObject;
import flixel.math.FlxMath;

import openfl.display.Shader;
import openfl.filters.BitmapFilter;
import openfl.filters.ShaderFilter;

/**
 * Cross engine utility helpers used by newer Psych/Twiddlefinger scripts.
 */
class CrossUtil
{
	public static inline function distanceBetween(p1:FlxPoint, p2:FlxPoint):Float
	{
		var dx:Float = p1.x - p2.x;
		var dy:Float = p1.y - p2.y;
		return Math.sqrt(dx * dx + dy * dy);
	}

	public static inline function quickCreateCam(defDraw:Bool = false):FlxCamera
	{
		var camera = new FlxCamera();
		camera.bgColor = 0x0;
		FlxG.cameras.add(camera, defDraw);
		return camera;
	}

	public static inline function getMapObjects<T>(map:Map<T, Dynamic>)
	{
		var objs = [];
		for (i in map.keys())
			objs.push(map.get(i));
		return objs;
	}

	public static function insertFlxCamera(idx:Int, camera:FlxCamera, defDraw:Bool = false)
	{
		if (camera == null)
			return;
		FlxG.cameras.insert(camera, idx, defDraw);
	}

	inline public static function betterLerp(val:Float, desiredVal:Float, ratio:Float, constantRatio:Bool = false)
	{
		if (constantRatio)
			return FlxMath.lerp(val, desiredVal, ratio);
		else
			return FlxMath.lerp(val, desiredVal, ratio * 60 * FlxG.elapsed);
	}

	public static function addShader(shader:Shader, ?camera:FlxCamera, forced:Bool = false)
	{
		if (shader == null || (!ClientPrefs.data.shaders && !forced))
			return;
		if (camera == null)
			camera = FlxG.camera;
		if (camera == null)
			return;

		var filter:ShaderFilter = new ShaderFilter(shader);
		var filters:Array<BitmapFilter> = camera.filters == null ? [] : camera.filters.copy();
		filters.push(filter);
		camera.filters = filters;
	}

	public static function removeShader(shader:Shader, ?camera:FlxCamera):Bool
	{
		if (shader == null)
			return false;
		if (camera == null)
			camera = FlxG.camera;
		if (camera == null || camera.filters == null)
			return false;

		var filters:Array<BitmapFilter> = camera.filters.copy();
		for (i in filters)
		{
			if (Std.isOfType(i, ShaderFilter))
			{
				var filter:ShaderFilter = cast i;
				if (filter.shader == shader)
				{
					filters.remove(i);
					camera.filters = filters;
					return true;
				}
			}
		}
		return false;
	}

	public static function addShaderFilter(shader:ShaderFilter, ?camera:FlxCamera, forced:Bool = false)
	{
		if (shader == null || (!ClientPrefs.data.shaders && !forced))
			return;
		if (camera == null)
			camera = FlxG.camera;
		if (camera == null)
			return;

		var filters:Array<BitmapFilter> = camera.filters == null ? [] : camera.filters.copy();
		filters.push(shader);
		camera.filters = filters;
	}

	public static function removeShaderFilter(shader:ShaderFilter, ?camera:FlxCamera):Bool
	{
		if (shader == null)
			return false;
		if (camera == null)
			camera = FlxG.camera;
		if (camera == null || camera.filters == null)
			return false;

		var filters:Array<BitmapFilter> = camera.filters.copy();
		for (i in filters)
		{
			if (Std.isOfType(i, ShaderFilter) && i == shader)
			{
				filters.remove(i);
				camera.filters = filters;
				return true;
			}
		}
		return false;
	}
}
