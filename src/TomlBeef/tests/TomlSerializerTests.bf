using System;
using System.Collections;
using TomlBeef;

namespace TomlBeef;

enum SerLogLevel
{
	Debug,
	Info,
	Warn
}

[TomlObject(Naming = .SnakeCase)]
struct SerEndpoint
{
	public String Host;
	public uint16 Port;
}

[TomlObject(Naming = .SnakeCase)]
class SerDatabase
{
	public String Url = new .() ~ delete _;
	public int32 PoolSize = 4;
	public double Timeout = 1.5;
}

[TomlObject(Naming = .SnakeCase)]
class SerPlugin
{
	public String Name ~ delete _;
	public bool Enabled;
}

[TomlObject(Naming = .SnakeCase)]
class SerServerConfig
{
	[TomlRequired] public String Name = new .() ~ delete _;
	public int32 Port = 8080;
	public uint8 Retries = 3;
	public float Ratio;
	public bool Debug;
	[TomlName("log-level")] public SerLogLevel Level = .Info;
	public TomlLocalDate Released;
	public TomlOffsetDateTime Started;
	public SerDatabase Db = new .() ~ delete _;
	public SerEndpoint Admin;
	public List<String> Tags = new .() ~ DeleteContainerAndItems!(_);
	public List<int64> Ports ~ delete _;
	public List<SerLogLevel> Levels = new .() ~ delete _;
	public List<SerPlugin> Plugins = new .() ~ DeleteContainerAndItems!(_);
	[TomlIgnore] public int Scratch = 42;
	int mPrivate = 7;
	public static int sShared = 1;

	public int Private => mPrivate;

	public ~this()
	{
		delete Admin.Host;
	}
}

[TomlObject]
class SerBaseSettings
{
	public String Title = new .() ~ delete _;
}

[TomlObject]
class SerDerivedSettings : SerBaseSettings
{
	public int32 Extra;
}

[TomlObject(Naming = .KebabCase)]
class SerNaming
{
	public int HTTPPort;
	public int Utf8Name;
	public int max_depth;
	[TomlName("a key.with dots")] public int Odd;
}

[TomlObject(Naming = .CamelCase)]
class SerCamel
{
	public int PoolSize;
	public int HTTPPort;
}

// Types the serializer does not know, with converters

struct SerVec3
{
	public float X, Y, Z;
}

/// [x, y, z], registered for every SerVec3
[TomlConverter(typeof(SerVec3))]
struct SerVec3Toml : ITomlConverter<SerVec3>
{
	public static Result<void, TomlParseError> Read(TomlValue value, TomlConvertContext context, ref SerVec3 target)
	{
		if (!value.TryGetArray(let array) || array.Count != 3)
			return .Err(context.MakeError("expected [x, y, z]"));
		float[3] parts = ?;
		for (int i < 3)
		{
			if (array.TryGetFloat(i, let asFloat))
				parts[i] = (float)asFloat;
			else if (array.TryGetInteger(i, let asInteger))
				parts[i] = asInteger;
			else
				return .Err(context.MakeError("expected [x, y, z]"));
		}
		target = .() { X = parts[0], Y = parts[1], Z = parts[2] };
		return .Ok;
	}

	public static Result<void, TomlParseError> Write(SerVec3 value, TomlConvertContext context)
	{
		let array = context.SetArray();
		array.Add((double)value.X);
		array.Add((double)value.Y);
		array.Add((double)value.Z);
		return .Ok;
	}
}

struct SerDuration
{
	public int64 mMilliseconds;
}

/// "1500ms", registered for every SerDuration
[TomlConverter(typeof(SerDuration))]
struct SerDurationToml : ITomlConverter<SerDuration>
{
	public static Result<void, TomlParseError> Read(TomlValue value, TomlConvertContext context, ref SerDuration target)
	{
		if (!value.TryGetString(let text) || !text.EndsWith("ms"))
			return .Err(context.MakeError("expected a duration like \"1500ms\""));
		switch (int64.Parse(text.Substring(0, text.Length - 2)))
		{
		case .Ok(let ms): target.mMilliseconds = ms;
		case .Err: return .Err(context.MakeError("expected a duration like \"1500ms\""));
		}
		return .Ok;
	}

	public static Result<void, TomlParseError> Write(SerDuration value, TomlConvertContext context)
	{
		context.Set(scope $"{value.mMilliseconds}ms");
		return .Ok;
	}
}

/// Whole seconds as an integer, used for one field with [TomlUseConverter]
struct SerSecondsToml : ITomlConverter<SerDuration>
{
	public static Result<void, TomlParseError> Read(TomlValue value, TomlConvertContext context, ref SerDuration target)
	{
		if (!value.TryGetInteger(let seconds))
			return .Err(context.MakeError("expected whole seconds"));
		target.mMilliseconds = seconds * 1000;
		return .Ok;
	}

	public static Result<void, TomlParseError> Write(SerDuration value, TomlConvertContext context)
	{
		context.Set(value.mMilliseconds / 1000);
		return .Ok;
	}
}

class SerColor
{
	public uint8 R, G, B;
}

/// "#rrggbb"; a class, so reading allocates when the target is null
[TomlConverter(typeof(SerColor))]
struct SerColorToml : ITomlConverter<SerColor>
{
	public static Result<void, TomlParseError> Read(TomlValue value, TomlConvertContext context, ref SerColor target)
	{
		uint32 rgb = 0;
		if (!value.TryGetString(let text) || text.Length != 7 || text[0] != '#')
			return .Err(context.MakeError("expected a color like \"#ff8800\""));
		switch (uint32.Parse(text.Substring(1), .HexNumber))
		{
		case .Ok(let parsed): rgb = parsed;
		case .Err: return .Err(context.MakeError("expected a color like \"#ff8800\""));
		}
		if (target == null)
		{
			// From the read's allocator when it has one, like everything else the read creates
			let allocator = context.Allocator;
			target = (allocator != null) ? new:allocator SerColor() : new SerColor();
		}
		target.R = (uint8)(rgb >> 16);
		target.G = (uint8)(rgb >> 8);
		target.B = (uint8)rgb;
		return .Ok;
	}

	public static Result<void, TomlParseError> Write(SerColor value, TomlConvertContext context)
	{
		if (value != null)
			context.Set(scope $"#{value.R:x2}{value.G:x2}{value.B:x2}");
		return .Ok;
	}
}

[TomlObject(Naming = .SnakeCase)]
class SerScene
{
	public SerVec3 Position;
	public List<SerVec3> Path = new .() ~ delete _;
	public SerDuration Timeout;
	[TomlUseConverter(typeof(SerSecondsToml))] public SerDuration Interval;
	public SerColor Tint ~ delete _;
	public List<SerColor> Palette = new .() ~ DeleteContainerAndItems!(_);
}

[TomlObject(Naming = .SnakeCase)]
class SerRoute
{
	public String Path ~ delete _;
	public int32 Weight = 1;
}

[TomlObject(Naming = .SnakeCase)]
class SerServerSection
{
	public String Host = new .() ~ delete _;
	public int32 Port;
	public List<String> Aliases = new .() ~ DeleteContainerAndItems!(_);
	public List<SerRoute> Routes = new .() ~ DeleteContainerAndItems!(_);
}

// Read through an allocator, which owns everything the read creates: no field deletes anything

[TomlObject(Naming = .SnakeCase)]
class SerArenaLimits
{
	public int32 MaxConnections;
}

[TomlObject(Naming = .SnakeCase)]
struct SerArenaEndpoint
{
	public String Host;
	public uint16 Port;
}

[TomlObject(Naming = .SnakeCase)]
class SerArenaServer
{
	public String Name;
	public List<String> Tags;
	public SerArenaLimits Limits;
	public SerArenaEndpoint Admin;
	public SerColor Tint;
	public List<SerColor> Palette;
}

[TomlObject(Naming = .SnakeCase)]
class SerArenaRoot
{
	public String Title;
	public List<SerArenaServer> Servers;
}

// A [TomlObject] type with a registered converter: the converter wins, everywhere the type appears

[TomlObject]
struct SerPoint
{
	public int32 X, Y;
}

/// "x,y" instead of the {X, Y} table [TomlObject] would give
[TomlConverter(typeof(SerPoint))]
struct SerPointToml : ITomlConverter<SerPoint>
{
	public static Result<void, TomlParseError> Read(TomlValue value, TomlConvertContext context, ref SerPoint target)
	{
		if (!value.TryGetString(let text))
			return .Err(context.MakeError("expected \"x,y\""));
		let comma = text.IndexOf(',');
		if (comma < 0)
			return .Err(context.MakeError("expected \"x,y\""));
		switch ((int32.Parse(text.Substring(0, comma)), int32.Parse(text.Substring(comma + 1))))
		{
		case (.Ok(let x), .Ok(let y)): target = .() { X = x, Y = y };
		default: return .Err(context.MakeError("expected \"x,y\""));
		}
		return .Ok;
	}

	public static Result<void, TomlParseError> Write(SerPoint value, TomlConvertContext context)
	{
		context.Set(scope $"{value.X},{value.Y}");
		return .Ok;
	}
}

/// {X, Y} spelled out as a two-item array, for one field
struct SerPointArrayToml : ITomlConverter<SerPoint>
{
	public static Result<void, TomlParseError> Read(TomlValue value, TomlConvertContext context, ref SerPoint target)
	{
		if (!value.TryGetArray(let array) || array.Count != 2)
			return .Err(context.MakeError("expected [x, y]"));
		int64 x = 0, y = 0;
		if (!array.TryGetInteger(0, out x) || !array.TryGetInteger(1, out y))
			return .Err(context.MakeError("expected [x, y]"));
		target = .() { X = (.)x, Y = (.)y };
		return .Ok;
	}

	public static Result<void, TomlParseError> Write(SerPoint value, TomlConvertContext context)
	{
		let array = context.SetArray();
		array.Add((int64)value.X);
		array.Add((int64)value.Y);
		return .Ok;
	}
}

[TomlObject]
class SerShape
{
	public SerPoint Origin;
	public List<SerPoint> Corners = new .() ~ delete _;
	[TomlUseConverter(typeof(SerPointArrayToml))] public SerPoint Anchor;
}

// Where path-less document calls find a type: its Key, or its name through Naming

[TomlObject(Key = "server")]
class SerKeyed
{
	public int32 Port;
}

[TomlObject(Naming = .SnakeCase)]
class SerHomeSection
{
	public int32 Port;
}

[TomlObject(Key = "tool.beef")]
struct SerToolSection
{
	public int32 Level;
}

// Renamed since an older file format: [TomlAlias] reads the old names, writing migrates to the new ones

[TomlObject(Key = "listener", Naming = .SnakeCase), TomlAlias("server")]
class SerListener
{
	[TomlAlias("hostname"), TomlAlias("host_name")] public String Host ~ delete _;
	[TomlAlias("port_number")] public int32 Port;
}

[TomlObject(Key = "net.listener"), TomlAlias("server")]
class SerMovedListener
{
	public int32 Port;
}

[TomlObject(Key = "server.http"), TomlAlias("server")]
class SerHttpSection
{
	public int32 Port;
}

[TomlObject]
class SerNumbers
{
	public float Ratio;
	public List<float> Ratios ~ delete _;
	public double Wide;
	public List<double> Wides ~ delete _;
	public int32 Size;
	public String Name ~ delete _;
}

// A struct that holds a String, freed by the object that has the list

[TomlObject]
struct SerPerson
{
	public String Name;
	public int32 Age;
}

[TomlObject]
class SerPeople
{
	public List<SerPerson> People ~ { if (_ != null) { for (let person in _) person.TomlRelease(); delete _; } };
}

// Structs in every kind of container, and in a struct (one that holds a List of itself)

[TomlObject]
struct SerTeam
{
	public String Title;
	public SerPerson Lead;
	public List<SerPerson> Members;
	public Dictionary<String, SerPerson> ByRole;
	public Dictionary<String, List<SerPerson>> Groups;
	public List<SerTeam> Sub;
}

[TomlObject]
class SerTeams
{
	public SerTeam Main ~ _.TomlRelease();
	public Dictionary<String, SerTeam> Other ~ { if (_ != null) { for (let entry in _) { delete entry.key; entry.value.TomlRelease(); } delete _; } };
}

// Values TOML, or the field, cannot hold

[TomlObject]
class SerDates
{
	public TomlLocalDate Day;
	public TomlLocalDateTime At;
	public TomlOffsetDateTime Stamp;
	public TomlLocalTime Time;
	public List<TomlLocalDate> Days;
	public SerLogLevel Level;
	public List<SerLogLevel> Levels;
}

[AllowDuplicates]
enum SerPort { Web = 80, Http = 80, Tls = 443, Round_table = 1 }

/// Two cases of one value, and names that hold `_table`, the generated code's own name for the table
[TomlObject]
class SerPorts
{
	public SerPort Port;
	public List<SerPort> Ports ~ delete _;
	public Dictionary<String, SerPort> price_table ~ DeleteDictionaryAndKeys!(_);
}

[TomlObject]
class SerRatio
{
	public float Ratio;
	public List<float> Ratios ~ delete _;
}

// Dictionary<String, T> fields: tables whose keys are the dictionary's

[TomlObject(Naming = .SnakeCase)]
struct SerPortRange
{
	public int32 Min;
	public int32 Max;
}

[TomlObject(Naming = .SnakeCase)]
class SerTheme
{
	public Dictionary<String, String> Colors ~ DeleteDictionaryAndKeysAndValues!(_);
	public Dictionary<String, int32> Sizes ~ DeleteDictionaryAndKeys!(_);
	public Dictionary<String, SerLogLevel> Levels ~ DeleteDictionaryAndKeys!(_);
	public Dictionary<String, SerDatabase> Databases ~ DeleteDictionaryAndKeysAndValues!(_);
	public Dictionary<String, SerPortRange> Ranges ~ DeleteDictionaryAndKeys!(_);
	public Dictionary<String, List<String>> Groups;
	public Dictionary<String, TomlLocalDate> Dates ~ DeleteDictionaryAndKeys!(_);
	public Dictionary<String, SerVec3> Points ~ DeleteDictionaryAndKeys!(_);

	public ~this()
	{
		if (Groups != null)
		{
			for (let group in Groups)
			{
				delete group.key;
				DeleteContainerAndItems!(group.value);
			}
			delete Groups;
		}
	}
}

[TomlObject]
class SerArenaTheme
{
	public Dictionary<String, String> Colors;
	public Dictionary<String, List<String>> Groups;
}

static class TomlSerializerTests
{
	const String cConfig = """
		name = "api"
		port = 9000
		retries = 5
		ratio = 2
		debug = true
		log-level = "Warn"
		released = 2024-05-01
		started = 2024-05-01T08:30:00Z
		tags = ["a", "b"]
		ports = [1, 2, 3]
		levels = ["Debug", "Warn"]
		scratch = 1

		[db]
		url = "postgres://db"
		pool_size = 16

		[admin]
		host = "localhost"
		port = 8443

		[[plugins]]
		name = "auth"
		enabled = true

		[[plugins]]
		name = "cache"
		""";

	static void ReadOk<T>(StringView toml, T target) where T : class, ITomlSerializable
	{
		if (TomlSerializer.Read(toml, target) case .Err(let err))
			Test.Assert(false, scope $"{err.mLine}:{err.mColumn}: {err.mMessage}");
	}

	[Test]
	public static void Read_FillsEveryKindOfField()
	{
		let config = scope SerServerConfig();
		config.Tags.Add(new String("old"));
		ReadOk(cConfig, config);

		Test.Assert(config.Name == "api" && config.Port == 9000 && config.Retries == 5);
		Test.Assert(config.Ratio == 2 && config.Debug && config.Level == .Warn);
		Test.Assert(config.Released == TomlLocalDate(2024, 5, 1));
		Test.Assert(config.Started.mHour == 8 && config.Started.mMinute == 30 && config.Started.mOffsetMinutes == 0);
		Test.Assert(config.Tags.Count == 2 && config.Tags[0] == "a" && config.Tags[1] == "b", "A read list replaces the old items");
		Test.Assert(config.Ports != null && config.Ports.Count == 3 && config.Ports[2] == 3, "A null List field gets a new list");
		Test.Assert(config.Levels.Count == 2 && config.Levels[0] == .Debug && config.Levels[1] == .Warn);
		Test.Assert(config.Db.Url == "postgres://db" && config.Db.PoolSize == 16 && config.Db.Timeout == 1.5, "Absent keys keep their values");
		Test.Assert(config.Admin.Host == "localhost" && config.Admin.Port == 8443);
		Test.Assert(config.Plugins.Count == 2 && config.Plugins[0].Name == "auth" && config.Plugins[0].Enabled);
		Test.Assert(config.Plugins[1].Name == "cache" && !config.Plugins[1].Enabled);
		Test.Assert(config.Scratch == 42 && config.Private == 7, "Ignored and private fields are not read");
	}

	[Test]
	public static void Write_ThenRead_RoundTrips()
	{
		let config = scope SerServerConfig();
		ReadOk(cConfig, config);
		let text = scope String();
		Test.Assert(TomlSerializer.Write(config, text) case .Ok);

		let copy = scope SerServerConfig();
		ReadOk(text, copy);
		let again = scope String();
		Test.Assert(TomlSerializer.Write(copy, again) case .Ok);
		Test.Assert(text == again, text);
		Test.Assert(text.Contains("log-level = \"Warn\"") && text.Contains("[[plugins]]") && text.Contains("pool_size = 16"), text);
		Test.Assert(!text.Contains("scratch") && !text.Contains("private"), text);
	}

	[Test]
	public static void Read_ReportsLocatedErrors()
	{
		(StringView toml, TomlErrorKind kind, StringView message, int32 line)[?] cases = .(
			("port = 1", .MissingKey, "name: missing required string", 0),
			("name = \"x\"\nport = \"80\"", .WrongType, "port: expected integer, found string", 2),
			("name = \"x\"\nretries = 300", .InvalidValue, "retries: 300 is outside the range 0 to 255", 2),
			("name = \"x\"\nlog-level = \"Loud\"", .InvalidValue, "log-level: 'Loud' is not one of Debug, Info, Warn", 2),
			("name = \"x\"\nlevels = [\"Info\", 3]", .WrongType, "[1]: expected string, found integer", 2),
			("name = \"x\"\n[admin]\nport = -1", .InvalidValue, "port: -1 is outside the range 0 to 65535", 3),
			("name = \"x\"\ndb = 5", .WrongType, "db: expected table, found integer", 2));
		for (let (toml, kind, message, line) in cases)
		{
			let config = scope SerServerConfig();
			switch (TomlSerializer.Read(toml, config))
			{
			case .Ok: Test.Assert(false, scope $"accepted: {toml}");
			case .Err(let err):
				Test.Assert(err.mKind == kind && err.mMessage == message, scope $"{toml}: {err.mKind} {err.mMessage}");
				Test.Assert(line == 0 || err.mLine == line, scope $"{toml}: line {err.mLine}");
			}
		}
	}

	[Test]
	public static void Serializer_FileWrappersRoundTrip()
	{
		let path = scope String();
		Test.Assert(System.IO.Path.GetTempFileName(path) case .Ok);
		defer System.IO.File.Delete(path).IgnoreError();

		let config = scope SerServerConfig();
		ReadOk(cConfig, config);
		Test.Assert(TomlSerializer.WriteFile(config, path) case .Ok);
		let copy = scope SerServerConfig();
		Test.Assert(TomlSerializer.ReadFile(path, copy) case .Ok);
		Test.Assert(copy.Port == 9000 && copy.Plugins.Count == 2 && copy.Level == .Warn);

		// Errors from a file name it
		Test.Assert(System.IO.File.WriteAllText(path, "name = \"x\"\nport = true\n") case .Ok);
		switch (TomlSerializer.ReadFile(path, copy))
		{
		case .Ok: Test.Assert(false);
		case .Err(let err): Test.Assert(err.mSource == path && err.mLine == 2 && err.mKind == .WrongType);
		}
	}

	[Test]
	public static void Inheritance_ReadsAndWritesBaseFields()
	{
		let settings = scope SerDerivedSettings();
		ReadOk("Title = \"t\"\nExtra = 3", settings);
		Test.Assert(settings.Title == "t" && settings.Extra == 3);
		let text = scope String();
		Test.Assert(TomlSerializer.Write(settings, text) case .Ok);
		Test.Assert(text == "Title = \"t\"\nExtra = 3\n", text);
	}

	[Test]
	public static void Converters_RegisteredAndPerField()
	{
		const String toml = """
			position = [1, 2.5, -3]
			path = [[0, 0, 0], [1, 1, 1]]
			timeout = "1500ms"
			interval = 30
			tint = "#ff8800"
			palette = ["#000000", "#ffffff"]
			""";
		let scene = scope SerScene();
		scene.Palette.Add(new SerColor());
		ReadOk(toml, scene);
		Test.Assert(scene.Position.X == 1 && scene.Position.Y == 2.5f && scene.Position.Z == -3);
		Test.Assert(scene.Path.Count == 2 && scene.Path[1].Y == 1);
		Test.Assert(scene.Timeout.mMilliseconds == 1500, "Registered converter");
		Test.Assert(scene.Interval.mMilliseconds == 30000, "[TomlUseConverter] wins over the registered one");
		Test.Assert(scene.Tint != null && scene.Tint.R == 0xff && scene.Tint.G == 0x88 && scene.Tint.B == 0);
		Test.Assert(scene.Palette.Count == 2 && scene.Palette[1].G == 0xff, "Old items are deleted, converters fill new ones");

		let text = scope String();
		Test.Assert(TomlSerializer.Write(scene, text) case .Ok);
		Test.Assert(text == """
			position = [1.0, 2.5, -3.0]
			path = [[0.0, 0.0, 0.0], [1.0, 1.0, 1.0]]
			timeout = "1500ms"
			interval = 30
			tint = "#ff8800"
			palette = ["#000000", "#ffffff"]

			""", text);

		// Converter errors are located at the value, naming its key or index
		let bad = scope SerScene();
		switch (TomlSerializer.Read("position = [1, 2]", bad))
		{
		case .Ok: Test.Assert(false);
		case .Err(let err): Test.Assert(err.mLine == 1 && err.mMessage == "position: expected [x, y, z]", scope String(err.mMessage));
		}
		switch (TomlSerializer.Read("palette = [\"#000000\", \"red\"]", bad))
		{
		case .Ok: Test.Assert(false);
		case .Err(let err): Test.Assert(err.mMessage == "[1]: expected a color like \"#ff8800\"", scope String(err.mMessage));
		}
	}

	[Test]
	public static void Document_MixesTypedAndHandWrittenData()
	{
		// One section is bound to a type; the rest is read and written by hand. Writing the object back
		// changes only what changed: comments, formatting and keys the type does not know stay.
		const String input = """
			# App configuration
			version = 3 # bumped by hand

			[server] # the public listener
			host = 'localhost' # bind address
			port = 0x1F90
			aliases = [
			  "a", # first
			  "b",
			]
			tls = true # not in SerServerSection

			# The routes
			[[server.routes]]
			path = "/"
			weight = 1

			[[server.routes]]
			path = "/api" # versioned
			weight = 5
			""";
		let doc = scope TomlDocument();
		Test.Assert(doc.Read(input, .() { MetadataMode = .PreserveStyle }) case .Ok);

		let server = scope SerServerSection();
		Test.Assert(doc.Deserialize("server", server) case .Ok);
		Test.Assert(server.Host == "localhost" && server.Port == 8080 && server.Aliases.Count == 2 && server.Routes.Count == 2);
		Test.Assert(doc.GetInteger("version", 0) == 3);

		// Unchanged: the document is written exactly as read
		Test.Assert(doc.Serialize("server", server) case .Ok);
		let unchanged = scope String();
		doc.Write(unchanged);
		Test.Assert(unchanged == scope $"{input}\n", unchanged);

		// Typed and hand-written changes side by side
		server.Port = 9090;
		server.Aliases[1].Set("c");
		server.Routes[1].Weight = 7;
		let added = new SerRoute();
		added.Path = new String("/health");
		server.Routes.Add(added);
		Test.Assert(doc.Serialize("server", server) case .Ok);
		doc.Set("version", 4);
		doc.Set("server.tls", false);

		let output = scope String();
		doc.Write(output);
		Test.Assert(output == """
			# App configuration
			version = 4 # bumped by hand

			[server] # the public listener
			host = 'localhost' # bind address
			port = 0x2382
			aliases = [
			  "a", # first
			  "c",
			]
			tls = false # not in SerServerSection

			# The routes
			[[server.routes]]
			path = "/"
			weight = 1

			[[server.routes]]
			path = "/api" # versioned
			weight = 7

			[[server.routes]]
			path = "/health"
			weight = 1

			""", output);

		// Shrinking the list removes the extra [[server.routes]]; a new section is created by path
		server.Routes.PopBack();
		delete server.Routes.PopBack();
		delete added;
		Test.Assert(doc.Serialize("server", server) case .Ok);
		Test.Assert(doc.Serialize("mirror.server", server) case .Ok);
		let reread = scope TomlDocument();
		let text = scope String();
		doc.Write(text);
		Test.Assert(reread.Read(text) case .Ok, text);
		Test.Assert(reread.TryGetArray("server.routes", let routes) && routes.Count == 1, text);
		Test.Assert(reread.GetInteger("mirror.server.port", 0) == 9090 && reread.GetBool("server.tls", true) == false, text);

		// Writing states every field: a key that was absent when read is written with the field's value
		let sparse = scope TomlDocument();
		Test.Assert(sparse.Read("[[routes]]\npath = \"/\"") case .Ok);
		let route = scope SerRoute();
		TomlTable first = null;
		Test.Assert(sparse.TryGetArray("routes", let sparseRoutes) && sparseRoutes.TryGetTable(0, out first));
		Test.Assert(first.Deserialize(route) case .Ok && first.Serialize(route) case .Ok);
		Test.Assert(first.GetInteger("weight", 0) == 1);
	}

	[Test]
	public static void Allocator_OwnsEverythingTheReadCreates()
	{
		// The types delete nothing, so any heap allocation by the read would show up as a leak
		// (test-leaks.sh): Strings, nested objects, Lists, list items, struct fields and
		// converter-created objects all come from the scoped arena and go with it.
		const String toml = """
			title = "arena"

			[[servers]]
			name = "a"
			tags = ["x", "y"]
			tint = "#010203"
			palette = ["#000000", "#ffffff"]
			[servers.limits]
			max_connections = 10
			[servers.admin]
			host = "localhost"
			port = 8443

			[[servers]]
			name = "b"
			tags = []
			""";
		let arena = scope BumpAllocator();
		let root = scope SerArenaRoot();
		Test.Assert(TomlSerializer.Read(toml, root, .(), arena) case .Ok);
		Test.Assert(root.Title == "arena" && root.Servers.Count == 2);
		let first = root.Servers[0];
		Test.Assert(first.Name == "a" && first.Tags.Count == 2 && first.Tags[1] == "y" && first.Limits.MaxConnections == 10);
		Test.Assert(first.Admin.Host == "localhost" && first.Admin.Port == 8443);
		Test.Assert(first.Tint.B == 3 && first.Palette.Count == 2 && first.Palette[1].R == 0xff);
		Test.Assert(root.Servers[1].Name == "b" && root.Servers[1].Tags.Count == 0 && root.Servers[1].Limits == null);

		// The document API takes the allocator too, and reading again drops the old items without
		// deleting them (the arena still owns them)
		let doc = scope TomlDocument();
		Test.Assert(doc.Read("[mirror]\ntitle = \"again\"\n[[mirror.servers]]\nname = \"c\"") case .Ok);
		Test.Assert(doc.Deserialize("mirror", root, arena) case .Ok);
		Test.Assert(root.Title == "again" && root.Servers.Count == 1 && root.Servers[0].Name == "c");
	}

	[Test]
	public static void Converters_WinOverTomlObject()
	{
		// SerPoint is a [TomlObject], but its registered converter decides its form everywhere, and
		// [TomlUseConverter] on a field wins over the registered one
		let shape = scope SerShape();
		ReadOk("Origin = \"1,2\"\nCorners = [\"0,0\", \"4,5\"]\nAnchor = [7, 8]", shape);
		Test.Assert(shape.Origin.X == 1 && shape.Origin.Y == 2);
		Test.Assert(shape.Corners.Count == 2 && shape.Corners[1].Y == 5);
		Test.Assert(shape.Anchor.X == 7 && shape.Anchor.Y == 8);

		let text = scope String();
		Test.Assert(TomlSerializer.Write(shape, text) case .Ok);
		Test.Assert(text == "Origin = \"1,2\"\nCorners = [\"0,0\", \"4,5\"]\nAnchor = [7, 8]\n", text);

		// Without a converter the same type is a table (its own [TomlObject] code)
		var point = SerPoint() { X = 3, Y = 4 };
		let doc = scope TomlDocument();
		Test.Assert(doc.Serialize(point, root: true) case .Ok);
		text.Clear();
		doc.Write(text);
		Test.Assert(text == "X = 3\nY = 4\n", text);
	}

	[Test]
	public static void Document_TypesKnowTheirTable()
	{
		let doc = scope TomlDocument();
		Test.Assert(doc.Read("Port = 99\n[server]\nPort = 1\n[ser_home_section]\nport = 2\n[tool.beef]\nLevel = 3") case .Ok);
		Test.Assert(SerKeyed.TomlKey == "server" && SerHomeSection.TomlKey == "ser_home_section" && SerToolSection.TomlKey == "tool.beef");

		let keyed = scope SerKeyed();
		Test.Assert(doc.Deserialize(keyed) case .Ok && keyed.Port == 1, "Key");
		let home = scope SerHomeSection();
		Test.Assert(doc.Deserialize(home) case .Ok && home.Port == 2, "type name through Naming");
		var tool = SerToolSection();
		Test.Assert(doc.Deserialize(ref tool) case .Ok && tool.Level == 3, "dotted Key");
		Test.Assert(doc.Deserialize(keyed, root: true) case .Ok && keyed.Port == 99, "root: true");
		Test.Assert(doc.Deserialize("tool.beef", keyed) case .Ok && keyed.Port == 99, "an explicit path wins; Port is absent there");

		// A missing table is an error, and writing creates it
		let empty = scope TomlDocument();
		Test.Assert(empty.Deserialize(keyed) case .Err(let err) && err.mKind == .MissingKey);
		keyed.Port = 7;
		Test.Assert(empty.Serialize(keyed) case .Ok && empty.Serialize(tool) case .Ok);
		let text = scope String();
		empty.Write(text);
		let reread = scope TomlDocument();
		Test.Assert(reread.Read(text) case .Ok, text);
		Test.Assert(reread.GetInteger("server.Port", 0) == 7 && reread.GetInteger("tool.beef.Level", 0) == 3 && reread.RootTable.Count == 2, text);

		// The whole-file wrappers use the root
		let whole = scope SerKeyed();
		ReadOk("Port = 5\n[server]\nPort = 6", whole);
		Test.Assert(whole.Port == 5);
	}

	/// An alias that is a parent of the new key: the old table stays, with the new one in it (moving it
	/// into itself lost the rest of it).
	[Test]
	public static void Aliases_ParentOfTheNewKey()
	{
		let doc = scope TomlDocument();
		Test.Assert(doc.Read("[server]\nPort = 3\nhost = \"a\"\n[server.tls]\non = true\n") case .Ok);
		let http = scope SerHttpSection();
		Test.Assert(doc.Deserialize(http) case .Ok && http.Port == 3);
		http.Port = 4;
		Test.Assert(doc.Serialize(http) case .Ok);
		let reread = scope TomlDocument();
		Test.Assert(reread.Read(doc.Write(.. scope String())) case .Ok);
		Test.Assert(reread.GetInteger("server.http.Port", 0) == 4 && reread.GetString("server.host", "") == "a" && reread.GetBool("server.tls.on", false));
		let again = scope SerHttpSection();
		Test.Assert(reread.Deserialize(again) case .Ok && again.Port == 4);
	}

	/// What TOML cannot hold, or a field cannot, is an error, not a value written or read as another.
	[Test]
	public static void Values_ThatDoNotFitAreErrors()
	{
		static void Rejects<T>(T source, StringView key) where T : ITomlSerializable
		{
			let doc = scope TomlDocument();
			Test.Assert(doc.Serialize(source, true) case .Err(let error) && error.mKind == .InvalidValue && error.mMessage.Contains(key),
				doc.Write(.. scope String()));
		}
		// Dates and times never set (month 0), as fields, List items and Dictionary values
		let dates = scope SerDates();
		Rejects(dates, "Day");
		dates.Day = .(2024, 5, 1);
		Rejects(dates, "At");
		dates.At = .(2024, 5, 1, 12, 0, 0, 0);
		dates.Stamp = .(2024, 5, 1, 12, 0, 0, 0, 0);
		Test.Assert(scope TomlDocument().Serialize(dates, true) case .Ok);
		dates.Days = scope:: .();
		dates.Days.Add(default);
		Rejects(dates, "Days");
		dates.Days.Clear();
		// An enum value that is no case, as a field and as an item
		dates.Level = (SerLogLevel)77;
		Rejects(dates, "Level");
		dates.Level = default;
		dates.Levels = scope:: .();
		dates.Levels.Add((SerLogLevel)77);
		Rejects(dates, "Levels");
		dates.Days = null;
		dates.Levels = null;

		// A finite number beyond a float; infinity stays
		let ratio = scope SerRatio();
		Test.Assert(TomlSerializer.Read("Ratio = 1e300", ratio) case .Err(let error) && error.mKind == .InvalidValue && error.mLine == 1);
		Test.Assert(TomlSerializer.Read("Ratios = [1.5, -1e39]", ratio) case .Err(let item) && item.mKind == .InvalidValue);
		Test.Assert(TomlSerializer.Read("Ratio = 3.4e38\nRatios = [inf, 1]", ratio) case .Ok);
		Test.Assert(ratio.Ratio == 3.4e38f && ratio.Ratios[0].IsInfinity && ratio.Ratios[1] == 1);
	}

	/// Writing an unchanged object into the document it came from changes nothing, however its values are
	/// written there; a changed float is written in its own shortest digits.
	[Test]
	public static void Values_UnchangedOnesKeepTheirText()
	{
		const String input = "Ratio = 0.1 # f\nRatios = [1_0.50, 2, 1e1, nan]\nWide = 10.500\nWides = [10, 1.5E+3, -0.0]\nSize = 0x00_FF\nName = 'raw'\n";
		let doc = scope TomlDocument();
		Test.Assert(doc.Read(input, .() { MetadataMode = .PreserveStyle }) case .Ok);
		let numbers = scope SerNumbers();
		Test.Assert(doc.Deserialize(numbers, true) case .Ok);
		Test.Assert(doc.Serialize(numbers, true) case .Ok);
		Test.Assert(doc.Write(.. scope String()) == input, doc.Write(.. scope String()));
		numbers.Ratio = 0.3f;
		numbers.Ratios[1] = 1e-7f;
		numbers.Wides[0] = 11;
		Test.Assert(doc.Serialize(numbers, true) case .Ok);
		let changed = doc.Write(.. scope String());
		Test.Assert(changed.StartsWith("Ratio = 0.3 # f\nRatios = [1_0.50, 1e-07, 1e1, nan]\nWide = 10.500\nWides = [11.0, 1.5E+3, -0.0]\nSize = 0x00_FF\n"), changed);
		let back = scope SerNumbers();
		Test.Assert(TomlSerializer.Read(changed, back) case .Ok && back.Ratio == 0.3f && back.Ratios[1] == 1e-7f);
	}

	/// A struct item that fails midway is in the list with what it read, which the list's owner frees
	/// (test-leaks.sh finds it otherwise).
	[Test]
	public static void Lists_StructItemsThatFailMidway()
	{
		let people = scope SerPeople();
		Test.Assert(TomlSerializer.Read("People = [{Name = \"a name long enough to be on the heap by itself\", Age = 1}, {Name = \"another name as long as that, or longer\", Age = \"x\"}]", people) case .Err(let error) && error.mKind == .WrongType);
		Test.Assert(people.People.Count == 2 && people.People[0].Age == 1 && people.People[1].Name.StartsWith("another"));
	}

	/// Two cases of one value: both names are read, the first is written.
	[Test]
	public static void Enums_WithRepeatedValues()
	{
		let ports = scope SerPorts();
		Test.Assert(TomlSerializer.Read("Port = \"Http\"\nPorts = [\"Http\", \"Tls\"]\n[price_table]\na = \"Http\"\nb = \"Round_table\"\n", ports) case .Ok);
		Test.Assert(ports.Port == .Web && ports.Ports[0] == .Http && ports.price_table["b"] == .Round_table);
		let output = scope String();
		Test.Assert(TomlSerializer.Write(ports, output) case .Ok);
		Test.Assert(output.Contains("Port = \"Web\"\nPorts = [\"Web\", \"Tls\"]\n") && output.Contains("a = \"Web\"\n") && output.Contains("b = \"Round_table\"\n"), output);
	}

	/// Reading again replaces what structs hold too: nothing of the first read is left behind (test-leaks.sh
	/// finds it otherwise), nor deleted twice, also after a read that failed midway.
	[Test]
	public static void Structs_ReadAgain()
	{
		static SerPerson Person(StringView name)
		{
			SerPerson person = .();
			person.Name = new $"{name}, a name long enough for the heap";
			person.Age = 3;
			return person;
		}
		static SerTeam Team(StringView name, int depth)
		{
			SerTeam team = .();
			team.Title = new $"the title of {name}, long enough for the heap";
			team.Lead = Person("the lead");
			team.Members = new .()..Add(Person("one"))..Add(Person("two"));
			team.ByRole = new .()..Add(new .("first"), Person("a role"));
			let group = new List<SerPerson>()..Add(Person("a member"));
			team.Groups = new .()..Add(new .("group"), group);
			team.Sub = new .();
			if (depth > 0)
				team.Sub.Add(Team("a sub", depth - 1));
			return team;
		}
		let teams = scope SerTeams();
		teams.Main = Team("main", 2);
		teams.Other = new .()..Add(new .("a"), Team("a", 1));
		let text = scope String();
		Test.Assert(TomlSerializer.Write(teams, text) case .Ok);
		for (int i < 3)
		{
			if (TomlSerializer.Read(text, teams) case .Err(let error))
				Test.FatalError(scope $"{error}\n{text}");
			Test.Assert(teams.Main.Sub[0].Sub[0].Members[1].Name.StartsWith("two") && teams.Other["a"].Groups["group"].Count == 1);
			Test.Assert(TomlSerializer.Read("[Main.Groups]\ngroup = 5\n[Other.b]\nTitle = \"a title long enough to be on the heap\"\nMembers = [{Name = 1}]", teams) case .Err);
		}
	}

	[Test]
	public static void Aliases_ReadOldNamesAndMigrateOnWrite()
	{
		const String old = """
			# app config
			[server] # the public listener
			hostname = "a" # bind address
			port_number = 80 # http
			extra = 1
			""";
		let doc = scope TomlDocument();
		Test.Assert(doc.Read(old, .() { MetadataMode = .PreserveStyle }) case .Ok);
		let listener = scope SerListener();
		Test.Assert(doc.Deserialize(listener) case .Ok);
		Test.Assert(listener.Host == "a" && listener.Port == 80, "read through the table and field aliases");

		// Writing renames the old table and keys in place: same position, comments kept
		listener.Port = 8080;
		Test.Assert(doc.Serialize(listener) case .Ok);
		let text = scope String();
		doc.Write(text);
		Test.Assert(text == """
			# app config
			[listener] # the public listener
			host = "a" # bind address
			port = 8080 # http
			extra = 1

			""", text);

		// Aliases are tried in order after the current name, and the current name wins over them
		let later = scope SerListener();
		Test.Assert(TomlSerializer.Read("host_name = \"b\"\nport = 1\nport_number = 2", later) case .Ok);
		Test.Assert(later.Host == "b" && later.Port == 1);

		// A table whose new home has another parent is moved there
		let moved = scope TomlDocument();
		Test.Assert(moved.Read("[server]\nPort = 3\n[other]\nx = 1") case .Ok);
		let movedListener = scope SerMovedListener();
		Test.Assert(moved.Deserialize(movedListener) case .Ok && movedListener.Port == 3);
		Test.Assert(moved.Serialize(movedListener) case .Ok);
		Test.Assert(!moved.RootTable.ContainsKey("server") && moved.GetInteger("net.listener.Port", 0) == 3 && moved.GetInteger("other.x", 0) == 1);
		text.Clear();
		moved.Write(text);
		let reread = scope TomlDocument();
		Test.Assert(reread.Read(text) case .Ok && reread.GetInteger("net.listener.Port", 0) == 3, text);
	}

	const String cTheme = """
		[colors]
		primary = "#3366ff"
		danger = "#cc2222"

		[sizes]
		small = 8
		large = 24

		[levels]
		app = "Info"
		db = "Warn"

		[databases.main]
		url = "postgres://a"
		pool_size = 8

		[databases.replica]
		url = "postgres://b"

		[ranges]
		http = { min = 80, max = 89 }

		[groups]
		admins = ["ann", "bob"]
		users = []

		[dates]
		launch = 2024-05-01

		[points]
		origin = [0, 0, 0]
		""";

	[Test]
	public static void Dictionary_ReadsTablesWithFreeKeys()
	{
		let theme = scope SerTheme();
		ReadOk(cTheme, theme);
		Test.Assert(theme.Colors.Count == 2 && theme.Colors["primary"] == "#3366ff" && theme.Colors["danger"] == "#cc2222");
		Test.Assert(theme.Sizes.Count == 2 && theme.Sizes["small"] == 8 && theme.Sizes["large"] == 24);
		Test.Assert(theme.Levels["app"] == .Info && theme.Levels["db"] == .Warn);
		Test.Assert(theme.Databases.Count == 2 && theme.Databases["main"].Url == "postgres://a" && theme.Databases["main"].PoolSize == 8);
		Test.Assert(theme.Databases["replica"].Url == "postgres://b" && theme.Databases["replica"].PoolSize == 4, "Absent keys keep the type's defaults");
		Test.Assert(theme.Ranges["http"].Min == 80 && theme.Ranges["http"].Max == 89);
		Test.Assert(theme.Groups["admins"].Count == 2 && theme.Groups["admins"][1] == "bob" && theme.Groups["users"].Count == 0);
		Test.Assert(theme.Dates["launch"] == TomlLocalDate(2024, 5, 1));
		Test.Assert(theme.Points["origin"].Z == 0 && theme.Points.Count == 1, "Values through a registered converter");

		// Reading again replaces the entries (the old keys and values are freed: see test-leaks.sh)
		ReadOk("[colors]\naccent = \"#00aa00\"\n[groups]\nops = [\"cy\"]", theme);
		Test.Assert(theme.Colors.Count == 1 && theme.Colors["accent"] == "#00aa00");
		Test.Assert(theme.Groups.Count == 1 && theme.Groups["ops"][0] == "cy");

		// A value of the wrong type is a located error naming its key
		let bad = scope SerTheme();
		switch (TomlSerializer.Read("[sizes]\nsmall = \"x\"", bad))
		{
		case .Ok: Test.Assert(false);
		case .Err(let err): Test.Assert(err.mKind == .WrongType && err.mLine == 2 && err.mMessage == "small: expected integer, found string", scope String(err.mMessage));
		}
	}

	[Test]
	public static void Dictionary_WritesAndUpdatesInPlace()
	{
		let theme = scope SerTheme();
		ReadOk(cTheme, theme);
		let text = scope String();
		Test.Assert(TomlSerializer.Write(theme, text) case .Ok);
		let copy = scope SerTheme();
		ReadOk(text, copy);
		Test.Assert(copy.Colors["danger"] == "#cc2222" && copy.Databases["replica"].Url == "postgres://b" && copy.Groups["admins"][0] == "ann", text);
		Test.Assert(copy.Ranges["http"].Max == 89 && copy.Points.ContainsKey("origin") && copy.Levels["db"] == .Warn, text);

		// Updating a PreserveStyle document: kept entries keep their comments and position, removed keys
		// disappear, new ones are added
		const String input = """
			[colors] # the palette
			primary = "#3366ff" # brand
			danger = "#cc2222" # errors
			""";
		let doc = scope TomlDocument();
		Test.Assert(doc.Read(input, .() { MetadataMode = .PreserveStyle }) case .Ok);
		let palette = scope SerTheme();
		Test.Assert(doc.Deserialize(palette, root: true) case .Ok);
		let removed = palette.Colors.GetAndRemove("danger").Value;
		delete removed.key;
		delete removed.value;
		palette.Colors.Add(new String("accent"), new String("#00aa00"));
		palette.Colors["primary"].Set("#2255ee");
		Test.Assert(doc.Serialize(palette, root: true) case .Ok);
		text.Clear();
		doc.Write(text);
		Test.Assert(text.StartsWith("[colors] # the palette\nprimary = \"#2255ee\" # brand\naccent = \"#00aa00\"\n"), text);
		Test.Assert(!text.Contains("danger"), text);
	}

	[Test]
	public static void Dictionary_ThroughAnAllocator()
	{
		// The arena owns the dictionary, its keys, its String values and its lists (see test-leaks.sh)
		let arena = scope BumpAllocator();
		let theme = scope SerArenaTheme();
		Test.Assert(TomlSerializer.Read("[Colors]\na = \"1\"\nb = \"2\"\n[Groups]\ng = [\"x\", \"y\"]", theme, .(), arena) case .Ok);
		Test.Assert(theme.Colors.Count == 2 && theme.Colors["b"] == "2" && theme.Groups["g"][1] == "y");
	}

	[Test]
	public static void Naming_SplitsWordsAndAcronyms()
	{
		let kebab = scope SerNaming() { HTTPPort = 1, Utf8Name = 2, max_depth = 3, Odd = 4 };
		let text = scope String();
		Test.Assert(TomlSerializer.Write(kebab, text) case .Ok);
		Test.Assert(text == "http-port = 1\nutf8-name = 2\nmax-depth = 3\n\"a key.with dots\" = 4\n", text);

		let camel = scope SerCamel() { PoolSize = 1, HTTPPort = 2 };
		text.Clear();
		Test.Assert(TomlSerializer.Write(camel, text) case .Ok);
		Test.Assert(text == "poolSize = 1\nhttpPort = 2\n", text);
	}
}
