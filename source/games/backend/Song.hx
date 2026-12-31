package games.backend;

import haxe.Json;

import openfl.utils.Assets;

import games.backend.Section;
import games.objects.Note;

typedef PreparedEventChart =
{
	final path:String;
	final source:Null<String>;
	final fileVersion:Null<sys.FileStat>;
	final chart:SwagSong;
	final format:Null<String>;
}

typedef SwagSong =
{
	var song:String;
	var notes:Array<SwagSection>;
	var events:Array<Dynamic>;
	var bpm:Float;
	var needsVoices:Bool;
	var speed:Float;

	var player1:String;
	var player2:String;
	var gfVersion:String;
	var stage:String;
	var format:String;
	@:optional var offset:Float;

	@:optional var gameOverChar:String;
	@:optional var gameOverSound:String;
	@:optional var gameOverLoop:String;
	@:optional var gameOverEnd:String;

	@:optional var disableNoteRGB:Bool;

	@:optional var arrowSkin:String;
	@:optional var splashSkin:String;

	@:optional var mania:Int;
	@:optional var keyCount:Int;
	@:optional var mapper:String;
	@:optional var musican:String;
}

class Song
{
	public var song:String = null;
	public var notes:Array<SwagSection>;
	public var events:Array<Dynamic>;
	public var bpm:Float;
	public var needsVoices:Bool = true;
	public var arrowSkin:String;

	public var splashSkin:String;
	public var gameOverChar:String;
	public var gameOverSound:String;
	public var gameOverLoop:String;
	public var gameOverEnd:String;
	public var disableNoteRGB:Bool = false;
	public var speed:Float = 1;
	public var stage:String;
	public var player1:String = 'bf';
	public var player2:String = 'dad';
	public var gfVersion:String = 'gf';

	public var mapper:String = 'N/A';
	public var musican:String = 'N/A';
	public var mania:Int = 3;
	public var format:String = 'psych_v1';

	/**
	 * Convert old-format charts (0.7.x and earlier) to psych_v1 format
	 */
	public static function convert(songJson:Dynamic):Void
	{
		if (songJson.gfVersion == null)
		{
			songJson.gfVersion = songJson.player3;
			if (Reflect.hasField(songJson, 'player3'))
				Reflect.deleteField(songJson, 'player3');
		}

		if (songJson.events == null)
		{
			songJson.events = [];
			if (songJson.notes != null) for (secNum in 0...songJson.notes.length)
			{
				var sec:SwagSection = songJson.notes[secNum];

				var i:Int = 0;
				var notes:Array<Dynamic> = sec.sectionNotes;
				var len:Int = notes.length;
				while (i < len)
				{
					var note:Array<Dynamic> = notes[i];
					if (note[1] < 0)
					{
						songJson.events.push([note[0], [[note[2], note[3], note[4]]]]);
						notes.remove(note);
						len = notes.length;
					}
					else
						i++;
				}
			}
		}

		var sectionsData:Array<SwagSection> = songJson.notes;
		if (sectionsData == null)
			return;

		for (section in sectionsData)
		{
			var beats:Null<Float> = cast section.sectionBeats;
			if (beats == null || Math.isNaN(beats))
			{
				var oldSteps:Dynamic = Reflect.field(section, 'lengthInSteps');
				section.sectionBeats = oldSteps != null && oldSteps > 0 ? oldSteps / 4 : 4;
				if (Reflect.hasField(section, 'lengthInSteps'))
					Reflect.deleteField(section, 'lengthInSteps');
			}

			for (note in section.sectionNotes)
			{
				if (!Std.isOfType(note[3], String) && note[3] != null)
					note[3] = Note.defaultNoteTypes[note[3]];
			}
		}
	}

	/**
	 * 把 Legacy（0.7.x）的相对 lane 语义转成 psych_v1 的绝对 lane 语义。
	 *
	 * Legacy:  note[1] ∈ 0..cols-1 表示 mustHitSection 那一侧，cols..2*cols-1 表示反侧。
	 * psych_v1: note[1] ∈ 0..cols-1 = 玩家侧，cols.. = 对手侧。
	 * 方向与 PE 1.0.4 的 Song.convert 一致，区别是这里按谱面实际列数算（支持 mania），
	 * 官方那边写死 4 键。
	 *
	 * 不能塞进 convert()：parseJSON 无条件调 convert，那样老谱面会被转 lane
	 * 却仍按 Pe-0.7.3 解释（双重转换）。只在"显式升级到 psych_v1"的路径调用。
	 */
	public static function convertNoteLanesToPsychV1(songJson:Dynamic, cols:Int = 4):Void
	{
		var sectionsData:Array<SwagSection> = songJson.notes;
		if (sectionsData == null) return;
		if (cols < 1) cols = 4;

		for (section in sectionsData)
		{
			var mustHit:Bool = (section.mustHitSection == true);
			for (note in section.sectionNotes)
			{
				if (note[1] < 0) continue; // 事件 note 用负数 lane，不参与
				var gottaHitNote:Bool = (note[1] < cols) ? mustHit : !mustHit;
				note[1] = (Std.int(note[1]) % cols) + (gottaHitNote ? 0 : cols);
			}
		}
	}

	/**
	 * convertNoteLanesToPsychV1 的逆运算：psych_v1 绝对 lane → Legacy 相对 lane。
	 * 供编辑器写 Legacy 谱面用，保证按 mustHitSection 解释的老引擎读出来归属不变。
	 */
	public static function convertNoteLanesToLegacy(songJson:Dynamic, cols:Int = 4):Void
	{
		var sectionsData:Array<SwagSection> = songJson.notes;
		if (sectionsData == null) return;
		if (cols < 1) cols = 4;

		for (section in sectionsData)
		{
			var mustHit:Bool = (section.mustHitSection == true);
			for (note in section.sectionNotes)
			{
				if (note[1] < 0) continue;
				var isPlayerSide:Bool = (note[1] < cols);
				var sameSide:Bool = (isPlayerSide == mustHit);
				note[1] = (Std.int(note[1]) % cols) + (sameSide ? 0 : cols);
			}
		}
	}

	private static function fixMissingFields(songJson:Dynamic):Void
	{
		if (songJson.song == null) songJson.song = 'Unknown';
		if (songJson.player2 == null) songJson.player2 = 'dad';
		if (songJson.speed == null) songJson.speed = 1;
		if (songJson.needsVoices == null) songJson.needsVoices = true;
		if (songJson.bpm == null)
		{
			if (songJson.notes != null && songJson.notes.length > 0 && songJson.notes[0].bpm != null)
				songJson.bpm = songJson.notes[0].bpm;
			else
				songJson.bpm = 100;
		}

		if (songJson.gfVersion == null)
		{
			songJson.gfVersion = songJson.player3;
			songJson.player3 = null;
		}

		if (songJson.events == null)
		{
			songJson.events = [];
			for (secNum in 0...songJson.notes.length)
			{
				var sec:SwagSection = songJson.notes[secNum];

				var i:Int = 0;
				var notes:Array<Dynamic> = sec.sectionNotes;
				var len:Int = notes.length;
				while (i < len)
				{
					var note:Array<Dynamic> = notes[i];
					if (note[1] < 0)
					{
						songJson.events.push([note[0], [[note[2], note[3], note[4]]]]);
						notes.remove(note);
						len = notes.length;
					}
					else
						i++;
				}
			}
		}

		if (songJson.mania == null)
		{
			var keyCount:Null<Float> = cast songJson.keyCount;
			if (keyCount != null && !Math.isNaN(keyCount) && keyCount > 0)
				songJson.mania = Std.int(keyCount) - 1;
			else
				songJson.mania = 3;
		}

		if (Reflect.hasField(songJson, 'keyCount'))
			Reflect.deleteField(songJson, 'keyCount');

		if (songJson.format == null)
			songJson.format = 'psych_v1_convert';
	}

	public function new(song, notes, bpm)
	{
		this.song = song;
		this.notes = notes;
		this.bpm = bpm;
	}

	public static var chartPath:String;
	public static var loadedSongName:String;
	public static var detectedFormat:String = 'unknown';
	public static var chartEngineVersion:String = 'Pe-0.7.3';
	public static var forceEngineVersion:String = null; // null=auto, 'Pe-0.7.3' or 'Pe-1.0.4' to force

	/**
	 * 当前谱面在内存里的 lane 语义：
	 *  - 'legacy'：相对 lane，note[1] 相对 mustHitSection 那一侧（0.7.x / legacy 编辑器输出）
	 *  - 'absolute'：绝对 lane，0..cols-1 玩家侧、cols.. 对手侧（psych_v1）
	 *
	 * 由 parseJSON 优先按已知 format 判定：psych_legacy 等旧格式按 legacy 相对 lane，
	 * 带其它未知 format 标记的谱面按绝对 lane，无 format 的 {"song":...} 老谱面按 legacy；
	 * 强制引擎版本优先于以上判定。
	 */
	public static var chartLaneSemantics:String = 'absolute';

	public static function loadFromJson(jsonInput:String, ?folder:String):SwagSong
	{
		if (folder == null)
			folder = jsonInput;
		final path = resolveChartPath(jsonInput, folder);
		PlayState.SONG = readChart(path, true);
		loadedSongName = folder;
		chartPath = path;
		#if windows
		chartPath = chartPath.replace('/', '\\');
		#end
		StageData.loadDirectory(PlayState.SONG);
		return PlayState.SONG;
	}

	/**
	 * 读取并解析一份谱面 JSON。
	 *
	 * `isSidecar` 用于附属文件（events.json / picospeaker.json）：
	 * 附属文件与主谱面共用 parseJSON，而 parseJSON 会写全局 chartEngineVersion；
	 * 运行期 events 的加载时机早于音符解析（PlayState.generateSong），
	 * 一旦它把版本冲掉，104 谱就会被按 073 规则解释，note 归属侧系统性反转。
	 * 所以附属文件走 writeGlobalVersion=false 的旁路，版本一律以主谱面为准。
	 */
	public static function getChart(jsonInput:String, ?folder:String, ?isSidecar:Bool = false):SwagSong
	{
		final path = resolveChartPath(jsonInput, folder == null ? jsonInput : folder);
		return readChart(path, !isSidecar);
	}

	public static function prepareEventChart(folder:String):PreparedEventChart
	{
		final path = resolveChartPath('events', folder);
		final startedAt = Date.now().getTime();
		final beforeRead = eventFileVersion(path);
		final source = readChartSource(path, true);
		// HXCPP's stat timestamps are in whole seconds. Recent writes need a content check.
		final fileVersion = source != null && beforeRead != null && startedAt - beforeRead.mtime.getTime() >= 2000
			&& matchesEventFileVersion(beforeRead, eventFileVersion(path)) ? beforeRead : null;
		var format:Null<String> = null;
		final chart = source == null ? null : parseChart(source, false, value -> format = value);
		return {path: path, source: source, fileVersion: fileVersion, chart: chart, format: format};
	}

	public static function getEventChart(folder:String, ?prepared:PreparedEventChart):SwagSong
	{
		final path = resolveChartPath('events', folder);
		final samePath = prepared != null && prepared.path == path;
		final unchangedFile = samePath && prepared.fileVersion != null && matchesEventFileVersion(prepared.fileVersion, eventFileVersion(path));
		final source = unchangedFile ? prepared.source : readChartSource(path, true);
		if (samePath && prepared.source == source)
		{
			if (prepared.format != null) detectedFormat = prepared.format;
			return prepared.chart;
		}
		return source == null ? null : parseChart(source, false);
	}

	static function eventFileVersion(path:String):Null<sys.FileStat>
	{
		#if MODS_ALLOWED
		try
		{
			final version = FileSystem.stat(path);
			if (version != null && (version.mode & 0xF000) == 0x8000 && version.mtime.getTime() > 0) return version;
		}
		catch (error:haxe.Exception) {}
		#end
		return null;
	}

	static function matchesEventFileVersion(previous:sys.FileStat, current:Null<sys.FileStat>):Bool
	{
		return current != null && previous.size == current.size && previous.dev == current.dev && previous.ino == current.ino
			&& previous.mtime.getTime() == current.mtime.getTime() && previous.ctime.getTime() == current.ctime.getTime();
	}

	public static function resolveChartPath(song:String, folder:String):String
	{
		final formattedFolder = Paths.formatToSongPath(folder);
		final formattedSong = Paths.formatToSongPath(song);
		var path = Paths.json('$formattedFolder/$formattedSong');
		#if (sys && MODS_ALLOWED)
		if (!FileSystem.exists(path))
		{
			var dash:Int = formattedSong.lastIndexOf('-');
			if (dash > 0)
			{
				var fallback = Paths.json('$formattedFolder/' + formattedSong.substr(0, dash));
				if (FileSystem.exists(fallback))
					return fallback;
			}
		}
		#end
		return path;
	}

	static function readChart(path:String, writeGlobalVersion:Bool):SwagSong
	{
		final source = readChartSource(path);
		return source == null ? null : parseChart(source, writeGlobalVersion);
	}

	static function readChartSource(path:String, optional:Bool = false):Null<String>
	{
		#if MODS_ALLOWED
		if (FileSystem.exists(path)) return File.getContent(path);
		#end
		return !optional || Assets.exists(path, TEXT) ? Assets.getText(path) : null;
	}

	/**
	 * Parse and normalize a chart without changing its note lanes.
	 * Recognized format markers take precedence over the JSON wrapper.
	 */
	public static function parseJSON(rawData:String, ?nameForError:String = null, ?convertTo:String = 'psych_v1',
			?writeGlobalVersion:Bool = true):SwagSong
	{
		return parseChart(rawData, writeGlobalVersion);
	}

	static function parseChart(rawData:String, writeGlobalVersion:Bool, ?onDetectedFormat:String->Void):SwagSong
	{
		var parsedJson:Dynamic = Json.parse(rawData);
		var rootFormat:Dynamic = Reflect.field(parsedJson, 'format');
		var wrappedSong:Dynamic = Reflect.field(parsedJson, 'song');
		var hasWrapper:Bool = wrappedSong != null && Type.typeof(wrappedSong) == TObject;

		if (hasWrapper)
		{
			parsedJson = wrappedSong;
		}

		var songJson:SwagSong = cast parsedJson;

		// Keep the historical preference for a known inner marker, but also accept one on the wrapper.
		var fmt:Dynamic = songJson.format;
		var formatFamily = getFormatFamily(fmt);
		var hasExplicitFormat = hasFormatMarker(fmt);
		if (formatFamily == null && hasWrapper)
		{
			if (!hasExplicitFormat && hasFormatMarker(rootFormat)) hasExplicitFormat = true;
			formatFamily = getFormatFamily(rootFormat);
			if (formatFamily != null)
				songJson.format = cast rootFormat;
		}
		// psych_legacy（旧版转换器/legacy 编辑器输出）使用相对 lane，见 getFormatFamily。
		// Wrapped exports from this importer retain section-relative lanes despite the v1 marker.
		if (hasWrapper && fmt == 'psych_v1_convert'
			&& Reflect.field(songJson, 'generatedBy') == 'Psych Engine v1.0.4 - Chart Editor V-Slice Importer')
			formatFamily = 'Pe-0.7.3';
		final format = formatFamily != null ? formatFamily : ((hasWrapper && !hasExplicitFormat) ? 'Pe-0.7.3' : 'Pe-1.0.x');
		detectedFormat = format;
		if (onDetectedFormat != null) onDetectedFormat(format);
		if (formatFamily == null && !hasExplicitFormat)
			songJson.format = format;
		final forcedEngine = forceEngineVersion != null && forceEngineVersion.length > 0;
		var absoluteLanes = forcedEngine ? (forceEngineVersion == 'Pe-1.0.4') : (format == 'Pe-1.0.x');

		// Auto-detect engine version from chart format, or use forced override
		// Both engines are supported natively at runtime (PlayState interprets notes accordingly)
		var localVersion:String = forcedEngine
			? forceEngineVersion
			: (absoluteLanes ? 'Pe-1.0.4' : 'Pe-0.7.3');

		// 附属文件（events / picospeaker）只贡献内容，不参与版本判定，也不覆盖主谱面的版本。
		if (writeGlobalVersion)
		{
			chartEngineVersion = localVersion;

			// 强制引擎版本（暂停菜单 Change Ver）按所选版本解释 lane，否则沿用文件实际存储的语义。
			chartLaneSemantics = absoluteLanes ? 'absolute' : 'legacy';
		}
		else if (chartEngineVersion != null && localVersion != chartEngineVersion)
		{
			// 开发期辅助：Release 下 trace 走隐藏 Console，看不见，仅供排查。
			// 玩家可见的告警在暂停菜单（PauseSubState 的 Event Format 行）。
			trace('NovaFlare: chart/sidecar version mismatch -> chart=$chartEngineVersion file=$localVersion');
		}

		// Always normalize (events, gfVersion, note types) but never convert note lanes
		convert(songJson);

		fixMissingFields(songJson);

		return songJson;
	}

	private static function hasFormatMarker(marker:Dynamic):Bool
	{
		return Std.isOfType(marker, String) && StringTools.trim(cast marker).length > 0;
	}

	private static function getFormatFamily(marker:Dynamic):Null<String>
	{
		if (!Std.isOfType(marker, String)) return null;
		var format:String = StringTools.trim(cast marker).toLowerCase();
		if (format.startsWith('psych_v1') || format == 'pe-1.0.x' || format == 'pe-1.0.4' || format == 'pe-1.0')
			return 'Pe-1.0.x';
		// psych_legacy is written by legacy-format converters (0.7.x relative lanes).
		if (format == 'psych_legacy' || format == 'pe-0.7.3' || format == 'pe-0.7.x')
			return 'Pe-0.7.3';
		return null;
	}

	public static function castVersion(songJson:SwagSong):SwagSong
	{
		convert(songJson);
		return songJson;
	}
}
