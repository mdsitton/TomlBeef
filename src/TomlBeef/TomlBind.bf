using System;
using System.Collections;
using FormatCore;
using internal FormatCore;
using internal TomlBeef;

namespace TomlBeef;

/// @brief Runtime support for the code [TomlObject] generates: each helper reads or checks one value,
/// so the generated methods stay a short call per field. Public because the generated code lives in
/// the user's types; not meant to be called directly.
///
/// The Read* helpers return whether the key was present: false leaves the field alone, and a missing
/// required key or a value of the wrong type is a located error. The Element* helpers read item `index`
/// of an array the same way.
public static class TomlBind
{
	/// The value at `key` if it has type `typeName`; false if the key is missing and not required.
	static Result<bool, TomlParseError> Lookup(TomlTable table, StringView key, bool required, StringView typeName, out TomlValue value)
	{
		// One lookup: a present value only needs its type checked
		if (!table.TryGetValue(key, out value))
		{
			if (!required)
				return false;
			Try!(table.RequireValue(key, key, typeName)); // the located MissingKey error
		}
		value = Try!(table.CheckValueType(key, key, value, typeName));
		return true;
	}

	/// @brief Read an integer and check it fits the field's type.
	/// @param table The table.
	/// @param key The key.
	/// @param required Whether a missing key is an error.
	/// @param min The field type's smallest value.
	/// @param max The field type's largest value (at most int64.MaxValue).
	/// @param value Receives the integer when the key is present.
	/// @return True if the key was present, or the error.
	public static Result<bool, TomlParseError> ReadInteger(TomlTable table, StringView key, bool required, int64 min, int64 max, out int64 value)
	{
		value = 0;
		if (!Try!(Lookup(table, key, required, "integer", let found)))
			return false;
		value = found.AsInteger;
		if (value < min || value > max)
			return .Err(table.MakeError(key, scope $"{value} is outside the range {min} to {max}"));
		return true;
	}

	/// @brief Read a float; an integer is accepted too.
	/// @param table The table.
	/// @param key The key.
	/// @param required Whether a missing key is an error.
	/// @param value Receives the number when the key is present.
	/// @return True if the key was present, or the error.
	public static Result<bool, TomlParseError> ReadFloat(TomlTable table, StringView key, bool required, out double value)
	{
		value = 0;
		TomlValue found;
		if (!table.TryGetValue(key, out found))
		{
			if (!required)
				return false;
			Try!(table.RequireValue(key, key, "float")); // the located MissingKey error
		}
		if (found case .Integer(let asInteger))
			value = asInteger;
		else
			value = Try!(table.CheckValueType(key, key, found, "float")).AsFloat;
		return true;
	}

	/// @brief Read a float field: as the double overload, within the range of a float.
	/// @param table The table.
	/// @param key The key.
	/// @param required Whether a missing key is an error.
	/// @param value Receives the number when the key is present.
	/// @return True if the key was present, or the error (a finite number that a float would hold as
	/// infinity is InvalidValue).
	public static Result<bool, TomlParseError> ReadFloat(TomlTable table, StringView key, bool required, out float value)
	{
		value = 0;
		double wide;
		if (!Try!(ReadFloat(table, key, required, out wide)))
			return false;
		value = (float)wide;
		if (value.IsInfinity && !wide.IsInfinity)
			return .Err(table.MakeError(key, scope $"{wide} is outside the range of a float"));
		return true;
	}

	/// @brief Read a boolean.
	/// @param table The table.
	/// @param key The key.
	/// @param required Whether a missing key is an error.
	/// @param value Receives the boolean when the key is present.
	/// @return True if the key was present, or the error.
	public static Result<bool, TomlParseError> ReadBool(TomlTable table, StringView key, bool required, out bool value)
	{
		value = false;
		if (!Try!(Lookup(table, key, required, "boolean", let found)))
			return false;
		value = found.AsBool;
		return true;
	}

	/// @brief Read a string (for String and enum fields; enums match their case names in generated code,
	/// which needs no reflection).
	/// @param table The table.
	/// @param key The key.
	/// @param required Whether a missing key is an error.
	/// @param value Receives the string, borrowed from the document, when the key is present.
	/// @return True if the key was present, or the error.
	public static Result<bool, TomlParseError> ReadString(TomlTable table, StringView key, bool required, out StringView value)
	{
		value = default;
		if (!Try!(Lookup(table, key, required, "string", let found)))
			return false;
		value = found.AsString;
		return true;
	}

	/// @brief Read an offset date-time.
	/// @param table The table.
	/// @param key The key.
	/// @param required Whether a missing key is an error.
	/// @param value The field, set when the key is present.
	/// @return True if the key was present, or the error.
	public static Result<bool, TomlParseError> ReadDateTime(TomlTable table, StringView key, bool required, ref TomlOffsetDateTime value)
	{
		if (!Try!(Lookup(table, key, required, "offset datetime", let found)))
			return false;
		value = found.AsOffsetDateTime;
		return true;
	}

	/// @brief Read a local date-time.
	/// @param table The table.
	/// @param key The key.
	/// @param required Whether a missing key is an error.
	/// @param value The field, set when the key is present.
	/// @return True if the key was present, or the error.
	public static Result<bool, TomlParseError> ReadDateTime(TomlTable table, StringView key, bool required, ref TomlLocalDateTime value)
	{
		if (!Try!(Lookup(table, key, required, "local datetime", let found)))
			return false;
		value = found.AsLocalDateTime;
		return true;
	}

	/// @brief Read a local date.
	/// @param table The table.
	/// @param key The key.
	/// @param required Whether a missing key is an error.
	/// @param value The field, set when the key is present.
	/// @return True if the key was present, or the error.
	public static Result<bool, TomlParseError> ReadDateTime(TomlTable table, StringView key, bool required, ref TomlLocalDate value)
	{
		if (!Try!(Lookup(table, key, required, "local date", let found)))
			return false;
		value = found.AsLocalDate;
		return true;
	}

	/// @brief Read a local time.
	/// @param table The table.
	/// @param key The key.
	/// @param required Whether a missing key is an error.
	/// @param value The field, set when the key is present.
	/// @return True if the key was present, or the error.
	public static Result<bool, TomlParseError> ReadDateTime(TomlTable table, StringView key, bool required, ref TomlLocalTime value)
	{
		if (!Try!(Lookup(table, key, required, "local time", let found)))
			return false;
		value = found.AsLocalTime;
		return true;
	}

	/// @brief Read a sub-table (for a [TomlObject] field).
	/// @param table The table.
	/// @param key The key.
	/// @param required Whether a missing key is an error.
	/// @param value Receives the sub-table when the key is present.
	/// @return True if the key was present, or the error.
	public static Result<bool, TomlParseError> ReadTable(TomlTable table, StringView key, bool required, out TomlTable value)
	{
		value = null;
		if (!Try!(Lookup(table, key, required, "table", let found)))
			return false;
		value = found.AsTable;
		return true;
	}

	/// @brief Read an array (for a List field).
	/// @param table The table.
	/// @param key The key.
	/// @param required Whether a missing key is an error.
	/// @param value Receives the array when the key is present.
	/// @return True if the key was present, or the error.
	public static Result<bool, TomlParseError> ReadArray(TomlTable table, StringView key, bool required, out TomlArray value)
	{
		value = null;
		if (!Try!(Lookup(table, key, required, "array", let found)))
			return false;
		value = found.AsArray;
		return true;
	}

	/// @brief Read a value of any type (for a converter field).
	/// @param table The table.
	/// @param key The key.
	/// @param required Whether a missing key is an error.
	/// @param value Receives the value when the key is present.
	/// @return True if the key was present, or the error.
	public static Result<bool, TomlParseError> ReadValue(TomlTable table, StringView key, bool required, out TomlValue value)
	{
		if (table.TryGetValue(key, out value))
			return true;
		if (required)
			return .Err(TomlErrors.Located(.MissingKey, scope $"{key}: missing required value", table.ProblemLocation()));
		return false;
	}

	/// Item `index` of `array` if it has type `typeName`, or a WrongType error located at the item.
	static Result<TomlValue, TomlParseError> Element(TomlArray array, int index, StringView typeName)
	{
		let value = array.GetValueAt(index);
		if (value.TypeName != typeName)
		{
			array.TryGetSourceRange(index, var range);
			return .Err(TomlErrors.Located(.WrongType, scope $"[{index}]: expected {typeName}, found {value.TypeName}", range));
		}
		return value;
	}

	/// @brief Read array item `index` as an integer within [min, max].
	/// @param array The array.
	/// @param index The item.
	/// @param min The element type's smallest value.
	/// @param max The element type's largest value.
	/// @return The integer, or the error.
	public static Result<int64, TomlParseError> ElementInteger(TomlArray array, int index, int64 min, int64 max)
	{
		let value = Try!(Element(array, index, "integer")).AsInteger;
		if (value < min || value > max)
			return .Err(array.MakeError(index, scope $"{value} is outside the range {min} to {max}"));
		return value;
	}

	/// @brief Read array item `index` as a float (an integer is accepted too).
	/// @param array The array.
	/// @param index The item.
	/// @return The number, or the error.
	public static Result<double, TomlParseError> ElementFloat(TomlArray array, int index)
	{
		if (array.GetValueAt(index) case .Integer(let asInteger))
			return (double)asInteger;
		return Try!(Element(array, index, "float")).AsFloat;
	}

	/// @brief Read array item `index` as ElementFloat does, within the range of a float.
	/// @param array The array.
	/// @param index The item.
	/// @return The number, or the error.
	public static Result<float, TomlParseError> ElementFloat32(TomlArray array, int index)
	{
		double wide = Try!(ElementFloat(array, index));
		float value = (float)wide;
		if (value.IsInfinity && !wide.IsInfinity)
			return .Err(array.MakeError(index, scope $"{wide} is outside the range of a float"));
		return value;
	}

	/// @brief Read array item `index` as a boolean.
	/// @param array The array.
	/// @param index The item.
	/// @return The boolean, or the error.
	public static Result<bool, TomlParseError> ElementBool(TomlArray array, int index)
	{
		return Try!(Element(array, index, "boolean")).AsBool;
	}

	/// @brief Read array item `index` as a string.
	/// @param array The array.
	/// @param index The item.
	/// @return The string (borrowed from the document), or the error.
	public static Result<StringView, TomlParseError> ElementString(TomlArray array, int index)
	{
		return Try!(Element(array, index, "string")).AsString;
	}

	/// @brief Read array item `index` as an offset date-time.
	/// @param array The array.
	/// @param index The item.
	/// @return The value, or the error.
	public static Result<TomlOffsetDateTime, TomlParseError> ElementOffsetDateTime(TomlArray array, int index)
	{
		return Try!(Element(array, index, "offset datetime")).AsOffsetDateTime;
	}

	/// @brief Read array item `index` as a local date-time.
	/// @param array The array.
	/// @param index The item.
	/// @return The value, or the error.
	public static Result<TomlLocalDateTime, TomlParseError> ElementLocalDateTime(TomlArray array, int index)
	{
		return Try!(Element(array, index, "local datetime")).AsLocalDateTime;
	}

	/// @brief Read array item `index` as a local date.
	/// @param array The array.
	/// @param index The item.
	/// @return The value, or the error.
	public static Result<TomlLocalDate, TomlParseError> ElementLocalDate(TomlArray array, int index)
	{
		return Try!(Element(array, index, "local date")).AsLocalDate;
	}

	/// @brief Read array item `index` as a local time.
	/// @param array The array.
	/// @param index The item.
	/// @return The value, or the error.
	public static Result<TomlLocalTime, TomlParseError> ElementLocalTime(TomlArray array, int index)
	{
		return Try!(Element(array, index, "local time")).AsLocalTime;
	}

	/// @brief Read array item `index` as a table (for a List of [TomlObject] items).
	/// @param array The array.
	/// @param index The item.
	/// @return The table, or the error.
	public static Result<TomlTable, TomlParseError> ElementTable(TomlArray array, int index)
	{
		return Try!(Element(array, index, "table")).AsTable;
	}

	/// @brief The key a field with [TomlAlias] names is stored under: `key` when present, else the first
	/// alias present, else `key` (so a missing required field reports its current name).
	/// @param table The table.
	/// @param key The field's current key.
	/// @param aliases Its older keys, in order.
	/// @return The key to read.
	public static StringView FindKey(TomlTable table, StringView key, params Span<StringView> aliases)
	{
		if (table.ContainsKey(key))
			return key;
		for (let alias in aliases)
		{
			if (table.ContainsKey(alias))
				return alias;
		}
		return key;
	}

	/// @brief Before a field with [TomlAlias] is written: when `key` is absent but an alias is present,
	/// rename that entry to `key` in place, so its position and comments stay and no stale copy is left.
	/// @param table The table.
	/// @param key The field's current key.
	/// @param aliases Its older keys, in order.
	public static void RenameAlias(TomlTable table, StringView key, params Span<StringView> aliases)
	{
		if (table.ContainsKey(key))
			return;
		for (let alias in aliases)
		{
			if (table.RenameKey(alias, key))
				return;
		}
	}

	/// @brief The table to write a [TomlObject] field into: the existing one under `key`, or a new one.
	/// @param table The table.
	/// @param key The key.
	/// @return The table.
	public static TomlTable WriteTable(TomlTable table, StringView key)
	{
		return table.WriteTableAt(key, true);
	}

	/// @brief The array to write a List field into: the existing one under `key`, or a new one.
	/// @param table The table.
	/// @param key The key.
	/// @param arrayOfTables Whether a new array is written as `[[key]]` sections.
	/// @return The array.
	public static TomlArray WriteArray(TomlTable table, StringView key, bool arrayOfTables)
	{
		return table.WriteArrayAt(key, arrayOfTables, true);
	}

	/// @brief Write list item `index`: replaces the array's item there (unchanged values stay clean), or
	/// appends when the array is shorter.
	/// @param array The array.
	/// @param index The item.
	/// @param value The value.
	public static void WriteItem(TomlArray array, int index, TomlInputValue value)
	{
		if (index < array.Count)
			array[index] = value;
		else
			array.Add(value);
	}

	/// @brief Write a double field. An integer there that reads as it (`10` for 10.0) stays.
	/// @param table The table.
	/// @param key The key.
	/// @param value The value.
	public static void WriteFloat(TomlTable table, StringView key, double value)
	{
		if (!table.TryGetValue(key, let held) || !Holds(held, value))
			table.Set(key, value);
	}

	/// @brief Write a float field, in its own shortest digits (`0.1`, not the double's
	/// `0.10000000149011612`). A number there that reads as it stays.
	/// @param table The table.
	/// @param key The key.
	/// @param value The value.
	public static void WriteFloat(TomlTable table, StringView key, float value)
	{
		if (!table.TryGetValue(key, let held) || !Holds(held, value))
			table.Set(key, Widened(value));
	}

	/// @brief Write list item `index` as WriteItem does, by WriteFloat's rules.
	/// @param array The array.
	/// @param index The item.
	/// @param value The value.
	public static void WriteFloatItem(TomlArray array, int index, double value)
	{
		if (index >= array.Count || !Holds(array.GetValueAt(index), value))
			WriteItem(array, index, value);
	}

	/// @brief The same for a float.
	/// @param array The array.
	/// @param index The item.
	/// @param value The value.
	public static void WriteFloatItem(TomlArray array, int index, float value)
	{
		if (index >= array.Count || !Holds(array.GetValueAt(index), value))
			WriteItem(array, index, Widened(value));
	}

	/// Whether a value reads as `value` in a double field.
	static bool Holds(TomlValue held, double value)
	{
		if (held case .Float(let number))
			return SameNumber(number, value);
		return held case .Integer(let integer) && SameNumber((double)integer, value);
	}

	/// The same in a float field.
	static bool Holds(TomlValue held, float value)
	{
		if (held case .Float(let number))
			return SameNumber((float)number, value);
		return held case .Integer(let integer) && SameNumber((float)(double)integer, value);
	}

	/// Equal, a zero with its sign and a NaN included.
	static bool SameNumber(double a, double b)
	{
		if (a.IsNaN || b.IsNaN)
			return a.IsNaN && b.IsNaN;
		return a == b && FloatBits.IsNegative(a) == FloatBits.IsNegative(b);
	}

	/// The double nearest to a float's shortest text, which is what is written, unless that rounds to
	/// another float.
	static double Widened(float value)
	{
		if (value.IsFinite)
		{
			let text = scope String();
			ShortestDouble.Append(text, value, FloatLayout.TomlCanonical);
			if (DecimalParse.ParseDouble(text, let nearest, false) && (float)nearest == value)
				return nearest;
		}
		return value;
	}

	/// @brief The table to write list item `index` (a [TomlObject]) into: the existing table there, a new
	/// table replacing another value there, or a new table appended.
	/// @param array The array.
	/// @param index The item.
	/// @return The table.
	public static TomlTable ItemTable(TomlArray array, int index)
	{
		if (index >= array.Count)
			return array.AddTable();
		if (array.GetValueAt(index) case .Table(let existing))
			return existing;
		return array.SetTable(index);
	}

	/// @brief Before a Dictionary field is written into its table: remove the table's keys the dictionary
	/// does not have, so the table ends up with exactly the dictionary's entries.
	/// @param table The dictionary's table.
	/// @param map The dictionary.
	public static void RemoveMissing<TValue>(TomlTable table, Dictionary<String, TValue> map)
	{
		for (int i = table.Count - 1; i >= 0; i--)
		{
			if (!map.ContainsKeyAlt(table.GetKeyAt(i)))
				table.RemoveAt(i);
		}
	}

	/// @brief Remove the items past the first `count`, after a list was written.
	/// @param array The array.
	/// @param count The list's length.
	public static void TrimArray(TomlArray array, int count)
	{
		while (array.Count > count)
			array.RemoveAt(array.Count - 1);
	}

	/// @brief Check that an unsigned field's value fits a TOML integer before it is written.
	/// @param key The key being written, for the message.
	/// @param value The value.
	/// @return .Ok, or InvalidValue when the value is above int64.MaxValue.
	public static Result<void, TomlParseError> CheckWritable(StringView key, uint64 value)
	{
		if (value > (uint64)int64.MaxValue)
			return .Err(TomlParseError(.InvalidValue, scope $"{key}: {value} is above the largest TOML integer", 0, 0, 0));
		return .Ok;
	}

	/// @brief Check that a date/time field holds one before it is written: one never set (month 0) would be
	/// text that does not read back.
	/// @param key The key being written, for the message.
	/// @param value The value.
	/// @return .Ok, or InvalidValue.
	public static Result<void, TomlParseError> CheckWritable(StringView key, TomlLocalDate value)
	{
		return Described(key, TomlDateRules.CheckDate(value.mYear, value.mMonth, value.mDay));
	}

	/// @brief The same for a local time.
	/// @param key The key being written, for the message.
	/// @param value The value.
	/// @return .Ok, or InvalidValue.
	public static Result<void, TomlParseError> CheckWritable(StringView key, TomlLocalTime value)
	{
		return Described(key, TomlDateRules.CheckTime(value.mHour, value.mMinute, value.mSecond, value.mNanosecond));
	}

	/// @brief The same for a local date-time.
	/// @param key The key being written, for the message.
	/// @param value The value.
	/// @return .Ok, or InvalidValue.
	public static Result<void, TomlParseError> CheckWritable(StringView key, TomlLocalDateTime value)
	{
		Try!(Described(key, TomlDateRules.CheckDate(value.mYear, value.mMonth, value.mDay)));
		return Described(key, TomlDateRules.CheckTime(value.mHour, value.mMinute, value.mSecond, value.mNanosecond));
	}

	/// @brief The same for an offset date-time.
	/// @param key The key being written, for the message.
	/// @param value The value.
	/// @return .Ok, or InvalidValue.
	public static Result<void, TomlParseError> CheckWritable(StringView key, TomlOffsetDateTime value)
	{
		Try!(Described(key, TomlDateRules.CheckDate(value.mYear, value.mMonth, value.mDay)));
		Try!(Described(key, TomlDateRules.CheckTime(value.mHour, value.mMinute, value.mSecond, value.mNanosecond)));
		return Described(key, TomlDateRules.CheckOffset(value.mOffsetMinutes));
	}

	/// The date rules' error as an InvalidValue of `key`.
	static Result<void, TomlParseError> Described(StringView key, Result<void, TomlParseError> checkedValue)
	{
		if (checkedValue case .Err(let error))
			return .Err(TomlParseError(.InvalidValue, scope $"{key}: {error.mMessage}", 0, 0, 0));
		return .Ok;
	}

	/// @brief The error for an enum value that is none of its cases, which has no name to write.
	/// @param key The key being written.
	/// @param value The value.
	/// @return An InvalidValue error.
	public static TomlParseError NoCase(StringView key, int64 value)
	{
		return TomlParseError(.InvalidValue, scope $"{key}: {value} is none of the enum's cases", 0, 0, 0);
	}

	/// @brief The error for a string that names no case of an enum field.
	/// @param table The table.
	/// @param key The key.
	/// @param name The string that was read.
	/// @param cases The case names, generated from the enum at compile time.
	/// @return An InvalidValue error located at the value.
	public static TomlParseError UnknownCase(TomlTable table, StringView key, StringView name, StringView cases)
	{
		return table.MakeError(key, scope $"'{name}' is not one of {cases}");
	}

	/// @brief The error for an array item that names no case of the list's enum type.
	/// @param array The array.
	/// @param index The item.
	/// @param name The string that was read.
	/// @param cases The case names, generated from the enum at compile time.
	/// @return An InvalidValue error located at the item.
	public static TomlParseError UnknownCase(TomlArray array, int index, StringView name, StringView cases)
	{
		return array.MakeError(index, scope $"'{name}' is not one of {cases}");
	}
}
