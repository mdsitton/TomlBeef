using System;
using System.Collections;
using FormatCore;
using internal FormatCore;
using internal TomlBeef;

namespace TomlBeef;

static class TomlWriterImpl
{
	public static void Write(TomlDocument doc, String outStr, TomlVersion version = .V1_1)
	{
		// Positions-only metadata carries no formats or comments, so it writes canonically
		if (doc.PreservesStyle)
			WritePreserving(doc, outStr, version, doc.Metadata);
		else
			WriteTable(doc.RootTable, scope String(), outStr, version);
	}

	/// @param path The table's header path. Shared by the whole walk: each level appends its key and
	/// truncates it again, so deep documents need no per-level copies.
	/// @param writeLines False for a dotted-key table, whose lines its parent already wrote.
	private static void WriteTable(TomlTable tbl, String path, String outStr, TomlVersion version, bool writeLines = true)
	{
		// Phase 1: scalar keys, inline tables, static arrays, and dotted-key tables as dotted lines
		if (writeLines)
			WriteLines(tbl, scope String(), outStr, version);

		// Phase 2: non-inline, non-array-element sub-tables as [header]
		for (int i = 0; i < tbl.Count; i++)
		{
			StringView key = tbl.GetKeyAt(i);
			TomlValue val = tbl.GetValueAt(i);

			if (val.IsTable)
			{
				TomlTable sub = val.AsTable;
				if (sub.Origin == .Implicit)
				{
					// Written as dotted lines in phase 1; only its [header] descendants remain
					int pathLength = path.Length;
					AppendPathSegment(key, path, version);
					WriteTable(sub, path, outStr, version, false);
					path.Length = pathLength;
				}
				else if (sub.Origin != .ArrayElement && sub.Origin != .InlineTable)
				{
					int pathLength = path.Length;
					AppendPathSegment(key, path, version);
					if (!IsHeaderImplied(sub))
					{
						outStr.Append("\n[");
						outStr.Append(path);
						outStr.Append("]\n");
					}
					WriteTable(sub, path, outStr, version);
					path.Length = pathLength;
				}
			}
		}

		// Phase 3: array-of-tables last to avoid absorbing parent keys
		for (int i = 0; i < tbl.Count; i++)
		{
			StringView key = tbl.GetKeyAt(i);
			TomlValue val = tbl.GetValueAt(i);

			if (val.IsArray)
			{
				TomlArray arr = val.AsArray;
				if (!IsWrittenInline(arr))
				{
					int pathLength = path.Length;
					AppendPathSegment(key, path, version);
					EmitArrayOfTables(arr, path, outStr, version);
					path.Length = pathLength;
				}
			}
		}
	}

	/// Phase 1 lines of `tbl`: scalars, inline tables and static arrays as `key = value`, and tables
	/// created by dotted keys (Implicit origin, which only the parser produces) as dotted lines, as the
	/// source wrote them. Writing those as headers instead would repeat the enclosing header's full
	/// path once per table, output that grows with path length times table count.
	/// @param keyPrefix The dotted key path from the enclosing header to `tbl` (empty for its own lines).
	private static void WriteLines(TomlTable tbl, String keyPrefix, String outStr, TomlVersion version)
	{
		for (int i = 0; i < tbl.Count; i++)
		{
			StringView key = tbl.GetKeyAt(i);
			TomlValue val = tbl.GetValueAt(i);
			switch (val)
			{
			case .Table(let sub):
				if (sub.Origin == .InlineTable)
					WritePrefixedKeyValLine(keyPrefix, key, val, outStr, version);
				else if (sub.Origin == .Implicit)
				{
					int prefixLength = keyPrefix.Length;
					AppendPathSegment(key, keyPrefix, version);
					// A dotted-key table emptied in code still exists: keep it as `a.b = {}`
					if (sub.Count == 0)
						outStr..Append(keyPrefix)..Append(" = {}\n");
					else
						WriteLines(sub, keyPrefix, outStr, version);
					keyPrefix.Length = prefixLength;
				}
			case .Array(let arr):
				if (IsWrittenInline(arr))
					WritePrefixedKeyValLine(keyPrefix, key, val, outStr, version);
			default:
				WritePrefixedKeyValLine(keyPrefix, key, val, outStr, version);
			}
		}
	}

	private static void WritePrefixedKeyValLine(StringView keyPrefix, StringView key, TomlValue val, String outStr, TomlVersion version)
	{
		if (!keyPrefix.IsEmpty)
			outStr..Append(keyPrefix)..Append('.');
		WriteKeyValLine(key, val, outStr, version);
	}

	/// Whether an array is written as `key = [...]` in phase 1 rather than as `[[key]]` blocks in phase 3:
	/// a static array, an empty one, and an array of tables that was given a value that is not a table
	/// (neither has a `[[header]]` form).
	[Inline]
	private static bool IsWrittenInline(TomlArray arr)
	{
		return arr.IsStatic || arr.Count == 0 || !arr.HoldsOnlyTables();
	}

	/// Whether a sub-table's [header] can be left out: it has no key/value lines of its own and a
	/// header below it defines it implicitly (`[a.b.c]` or `[[a.b.c]]` defines `a` and `a.b`). Without
	/// this, a 4000-segment dotted key writes 4000 cumulative headers, output quadratic in the input.
	/// A table with no content and no sub-table headers keeps its header, or it would disappear.
	/// (Inlined: asked for every table, a call costs 3% of a write of many small ones.)
	[Inline]
	private static bool IsHeaderImplied(TomlTable tbl)
	{
		bool hasSubHeader = false;
		for (int i = 0; i < tbl.Count; i++)
		{
			switch (tbl.GetValueAt(i))
			{
			case .Table(let sub):
				// Inline and dotted-key tables are written as lines under this header
				if (sub.Origin == .InlineTable || sub.Origin == .Implicit)
					return false;
				hasSubHeader = true;
			case .Array(let arr):
				if (IsWrittenInline(arr))
					return false;
				hasSubHeader = true;
			default:
				return false;
			}
		}
		return hasSubHeader;
	}

	private static void AppendPathSegment(StringView key, String path, TomlVersion version)
	{
		if (!path.IsEmpty)
			path.Append('.');
		AppendKey(key, path, version);
	}

	/// (Out of line: inlined, it makes WriteTable's frame larger for every table.)
	[NoInline]
	private static void EmitArrayOfTables(TomlArray arr, String path, String outStr, TomlVersion version)
	{
		for (int i = 0; i < arr.Count; i++)
		{
			outStr.Append("\n[[");
			outStr.Append(path);
			outStr.Append("]]\n");

			WriteTable(arr.GetValueAt(i).AsTable, path, outStr, version);
		}
	}

	private static void WriteKeyValLine(StringView key, TomlValue val, String outStr, TomlVersion version)
	{
		WriteKey(key, outStr, version);
		outStr.Append(" = ");
		WriteValue(val, outStr, version);
		outStr.Append("\n");
	}

	private static void WriteKey(StringView key, String outStr, TomlVersion version)
	{
		AppendKey(key, outStr, version);
	}

	private static void AppendKey(StringView key, String dest, TomlVersion version)
	{
		if (IsBareKey(key))
			dest.Append(key);
		else
			WriteBasicString(key, dest, version);
	}

	private static void WriteValue(TomlValue val, String outStr, TomlVersion version)
	{
		switch (val)
		{
		case .String(let s):
			if (PrefersLiteral(s))
				outStr..Append('\'')..Append(s)..Append('\'');
			else
				WriteBasicString(s, outStr, version);
		case .Integer(let v):     v.ToString(outStr);
		case .Float(let v):
			if (v.IsInfinity)
			{
				if (v > 0) outStr.Append("inf");
				else outStr.Append("-inf");
			}
			else if (v.IsNaN)
			{
				outStr.Append("nan");
			}
			else
			{
				// The shortest round-trip text (corlib's, which ignores the culture), `.0` when it has neither
				// point nor exponent so that it stays a float. This is FormatCore's TomlCanonical layout
				// written in place: ShortestDouble.Append measured 20% more instructions on float-heavy
				// writes (bench/compare floats), so the canonical writer keeps corlib's text as it is.
				if (v == 0.0 && (1.0 / v) < 0.0)
					outStr.Append("-0.0");
				else
				{
					int before = outStr.Length;
					v.ToString(outStr);
					bool isFloat = false;
					for (int i = before; i < outStr.Length; i++)
					{
						char8 c = outStr[i];
						if (c == '.' || c == 'e' || c == 'E')
						{
							isFloat = true;
							break;
						}
					}
					if (!isFloat)
						outStr.Append(".0");
				}
			}
		case .Bool(let v):        outStr.Append(v ? "true" : "false");
		case .OffsetDateTime(let v): WriteOffsetDateTime(v, outStr);
		case .LocalDateTime(let v):  WriteLocalDateTime(v, outStr);
		case .LocalDate(let v):      WriteLocalDate(v, outStr);
		case .LocalTime(let v):      WriteLocalTime(v, outStr);
		case .Array(let arr):     WriteInlineArray(arr, outStr, version);
		case .Table(let tbl):     WriteInlineTable(tbl, outStr, version);
		}
	}

	/// Whether a plain-mode string value reads better as a literal string: it has a backslash or double
	/// quote that a basic string would escape (a Windows path, a regex), and a literal can hold it
	/// (no single quote, no control characters; a tab also stays basic, where `\t` is visible).
	private static bool PrefersLiteral(StringView s)
	{
		bool needsEscapes = false;
		for (let c in s.RawChars)
		{
			if (c == '\'' || (uint8)c < 0x20 || (uint8)c == 0x7F)
				return false;
			if (c == '\\' || c == '"')
				needsEscapes = true;
		}
		return needsEscapes && TomlChar.IsUtf8(s);
	}

	/// Appends the bytes of `s` from `from` that a basic string holds as they are: printable ASCII other than
	/// `"` and `\`. @return The offset after them.
	[Inline]
	private static int AppendPlainRun(StringView s, int from, String outStr)
	{
		char8* p = s.Ptr;
		int n = s.Length;
		int i = from;
		while (i < n && (uint8)p[i] >= 0x20 && (uint8)p[i] < 0x7F && p[i] != '"' && p[i] != '\\')
			i++;
		if (i > from)
			outStr.Append(p + from, i - from);
		return i;
	}

	/// Appends the character of a basic string that starts with the non-ASCII byte `s[i]`, or U+FFFD for a
	/// byte that is not UTF-8 (text set in code: TOML cannot hold it, and as it is the document would not read
	/// back). @return The bytes taken.
	[NoInline]
	private static int AppendNonAscii(StringView s, int i, String outStr)
	{
		int length = Utf8.ValidSequenceLength(s.Ptr, i, s.Length);
		if (length == 0)
		{
			outStr.Append("\u{FFFD}");
			return 1;
		}
		outStr.Append(s.Ptr + i, length);
		return length;
	}

	private static void WriteBasicString(StringView s, String outStr, TomlVersion version)
	{
		outStr.Append('"');
		for (int i = 0; i < s.Length; i++)
		{
			i = AppendPlainRun(s, i, outStr);
			if (i == s.Length)
				break;
			char8 c = s[i];
			switch (c)
			{
			case '"':  outStr.Append("\\\""); break;
			case '\\': outStr.Append("\\\\"); break;
			case '\b': outStr.Append("\\b"); break;
			case '\t': outStr.Append("\\t"); break;
			case '\n': outStr.Append("\\n"); break;
			case '\f': outStr.Append("\\f"); break;
			case '\r': outStr.Append("\\r"); break;
			case (char8)0x1B:
			if (version == .V1_0)
				outStr.Append("\\u001b");
			else
				outStr.Append("\\e");
			break;
			default:
				if ((uint8)c >= 0x80)
					i += AppendNonAscii(s, i, outStr) - 1;
				else if ((uint8)c < 0x20 || (uint8)c == 0x7F)
				{
					outStr.Append("\\u00");
					uint8 cb = (uint8)c;
					outStr.Append(TomlChar.HexDigitChar((cb >> 4) & 0x0F));
					outStr.Append(TomlChar.HexDigitChar(cb & 0x0F));
				}
				else
				{
					outStr.Append(c);
				}
			}
		}
		outStr.Append('"');
	}

	private static void WriteLiteralString(StringView s, String outStr, TomlVersion version)
	{
		// Pre-scan: literal strings can't contain ', newlines, or control chars (except tab), nor what is
		// not UTF-8
		bool fits = TomlChar.IsUtf8(s);
		for (int i = 0; i < s.Length && fits; i++)
		{
			char8 c = s[i];
			fits = !(c == '\'' || c == '\n' || c == '\r' || (uint8)c == 0x7F || ((uint8)c < 0x20 && c != '\t'));
		}
		if (!fits)
		{
			WriteBasicString(s, outStr, version);
			return;
		}
		outStr.Append('\'');
		outStr.Append(s);
		outStr.Append('\'');
	}

	/// @param leadingNewline Emit a newline after the opening quotes. Forced when the content starts
	/// with a newline, since the spec trims the first newline after the delimiter.
	private static void WriteMultiLineBasicString(StringView s, String outStr, TomlVersion version, bool leadingNewline = true)
	{
		outStr.Append('"'); outStr.Append('"'); outStr.Append('"');
		if (leadingNewline || s.StartsWith('\n') || s.StartsWith('\r'))
			outStr.Append('\n');
		for (int i = 0; i < s.Length; i++)
		{
			i = AppendPlainRun(s, i, outStr);
			if (i == s.Length)
				break;
			char8 c = s[i];
			switch (c)
			{
			case '"': outStr.Append("\\\""); break;
			case '\\': outStr.Append("\\\\"); break;
			case '\b': outStr.Append("\\b"); break;
			case '\t': outStr.Append("\\t"); break;
			case '\n': outStr.Append('\n'); break;
			case '\f': outStr.Append("\\f"); break;
			case '\r': outStr.Append("\\r"); break;
			default:
				if ((uint8)c >= 0x80)
					i += AppendNonAscii(s, i, outStr) - 1;
				else if ((uint8)c < 0x20 || (uint8)c == 0x7F)
				{
					outStr.Append("\\u00");
					uint8 cb = (uint8)c;
					outStr.Append(TomlChar.HexDigitChar((cb >> 4) & 0x0F));
					outStr.Append(TomlChar.HexDigitChar(cb & 0x0F));
				}
				else
				{
					outStr.Append(c);
				}
			}
		}
		outStr.Append('"'); outStr.Append('"'); outStr.Append('"');
	}

	/// @param leadingNewline Emit a newline after the opening quotes. Forced when the content starts
	/// with a newline, since the spec trims the first newline after the delimiter.
	private static void WriteMultiLineLiteralString(StringView s, String outStr, TomlVersion version, bool leadingNewline = true)
	{
		// Pre-scan: multiline literal strings can't contain ''' or control chars (except tab/newline)
		// Bare \r is also rejected
		for (int i = 0; i < s.Length - 2; i++)
		{
			if (s[i] == '\'' && s[i + 1] == '\'' && s[i + 2] == '\'')
			{
				WriteMultiLineBasicString(s, outStr, version, leadingNewline);
				return;
			}
		}
		bool fits = TomlChar.IsUtf8(s);
		for (int i = 0; i < s.Length && fits; i++)
		{
			char8 c = s[i];
			fits = !(c == '\r' || (uint8)c == 0x7F || ((uint8)c < 0x20 && c != '\t' && c != '\n'));
		}
		if (!fits)
		{
			WriteMultiLineBasicString(s, outStr, version, leadingNewline);
			return;
		}
		outStr.Append('\''); outStr.Append('\''); outStr.Append('\'');
		if (leadingNewline || s.StartsWith('\n'))
			outStr.Append('\n');
		outStr.Append(s);
		outStr.Append('\''); outStr.Append('\''); outStr.Append('\'');
	}

	private static void WriteOffsetDateTime(TomlOffsetDateTime dt, String outStr)
	{
		FormatDate(dt.mYear, dt.mMonth, dt.mDay, outStr);
		outStr.Append('T');
		FormatTime(dt.mHour, dt.mMinute, dt.mSecond, dt.mNanosecond, outStr);
		if (dt.mOffsetMinutes == 0)
			outStr.Append('Z');
		else
		{
			int32 absOff = dt.mOffsetMinutes;
			if (absOff < 0) { outStr.Append('-'); absOff = -absOff; }
			else outStr.Append('+');
			Pad2(absOff / 60, outStr);
			outStr.Append(':');
			Pad2(absOff % 60, outStr);
		}
	}

	private static void WriteLocalDateTime(TomlLocalDateTime dt, String outStr)
	{
		FormatDate(dt.mYear, dt.mMonth, dt.mDay, outStr);
		outStr.Append('T');
		FormatTime(dt.mHour, dt.mMinute, dt.mSecond, dt.mNanosecond, outStr);
	}

	private static void WriteLocalDate(TomlLocalDate d, String outStr)
	{
		FormatDate(d.mYear, d.mMonth, d.mDay, outStr);
	}

	private static void WriteLocalTime(TomlLocalTime t, String outStr)
	{
		FormatTime(t.mHour, t.mMinute, t.mSecond, t.mNanosecond, outStr);
	}

	private static void WriteInlineArray(TomlArray arr, String outStr, TomlVersion version)
	{
		outStr.Append('[');
		for (int i = 0; i < arr.Count; i++)
		{
			if (i > 0) outStr.Append(", ");
			WriteValue(arr.GetValueAt(i), outStr, version);
		}
		outStr.Append(']');
	}

	private static void WriteInlineTable(TomlTable tbl, String outStr, TomlVersion version)
	{
		outStr.Append('{');
		for (int i = 0; i < tbl.Count; i++)
		{
			if (i > 0) outStr.Append(", ");
			WriteKey(tbl.GetKeyAt(i), outStr, version);
			outStr.Append(" = ");
			WriteValue(tbl.GetValueAt(i), outStr, version);
		}
		outStr.Append('}');
	}

	private static void FormatDate(int32 y, int32 m, int32 d, String outStr)
	{
		Pad4(y, outStr); outStr.Append('-');
		Pad2(m, outStr); outStr.Append('-');
		Pad2(d, outStr);
	}

	private static void FormatTime(int32 h, int32 min, int32 s, int64 ns, String outStr)
	{
		Pad2(h, outStr); outStr.Append(':');
		Pad2(min, outStr); outStr.Append(':');
		Pad2(s, outStr);
		if (ns > 0)
		{
			String nsStr = scope String();
			ns.ToString(nsStr);
			while (nsStr.Length < 9) nsStr.Insert(0, '0');
			while (nsStr.Length > 0 && nsStr[nsStr.Length - 1] == '0')
				nsStr.Remove(nsStr.Length - 1);
			if (!nsStr.IsEmpty)
			{
				outStr.Append('.');
				outStr.Append(nsStr);
			}
		}
	}

	private static void Pad2(int32 val, String outStr)
	{
		if (val < 10) outStr.Append('0');
		val.ToString(outStr);
	}

	private static void Pad4(int32 val, String outStr)
	{
		if (val < 10) outStr.Append("000");
		else if (val < 100) outStr.Append("00");
		else if (val < 1000) outStr.Append('0');
		val.ToString(outStr);
	}

	private static bool IsBareKey(StringView key)
	{
		if (key.IsEmpty) return false;
		for (int i = 0; i < key.Length; i++)
		{
			if (!TomlChar.IsBareKeyChar(key[i]))
				return false;
		}
		return true;
	}
}
