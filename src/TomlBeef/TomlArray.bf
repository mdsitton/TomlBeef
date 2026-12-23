using System;
using System.Collections;
using internal TomlBeef;

namespace TomlBeef;

/// @brief Safe wrapper for assigning scalar values to array elements and table entries.
/// Implicit conversions from scalar types allow natural syntax:
/// `arr[0] = "hello"`, `entry.Value = 42`.
/// Does not expose `TomlValue`, `TomlArray`, or `TomlTable` — closing the ownership hole.
public struct TomlInputValue
{
	internal enum SlotKind : uint8
	{
		Invalid,
		String,
		Integer,
		Float,
		Bool,
		OffsetDateTime,
		LocalDateTime,
		LocalDate,
		LocalTime
	}

	internal SlotKind mKind;
	internal StringView mStringValue;
	internal int64 mIntValue;
	internal double mFloatValue;
	internal bool mBoolValue;
	internal TomlOffsetDateTime mOffsetDateTimeValue;
	internal TomlLocalDateTime mLocalDateTimeValue;
	internal TomlLocalDate mLocalDateValue;
	internal TomlLocalTime mLocalTimeValue;

	internal bool IsValid => mKind != .Invalid;

	/// Whether this input equals an existing value (same rules as TomlValue.IsSemanticallyEqualTo).
	/// Strings are compared in place so an unchanged assignment allocates nothing in the arena.
	internal bool Matches(TomlValue existing)
	{
		if (mKind == .String)
			return existing case .String(let s) && s == mStringValue;
		var copy = this;
		return copy.Materialize(null).IsSemanticallyEqualTo(existing);
	}

	/// @brief Materialize the value into a TomlValue, allocating strings through the document store.
	internal TomlValue Materialize(TomlDocumentStore store) mut
	{
		switch (mKind)
		{
		case .String:    return .String(store.NewString(mStringValue));
		case .Integer:   return .Integer(mIntValue);
		case .Float:     return .Float(mFloatValue);
		case .Bool:      return .Bool(mBoolValue);
		case .OffsetDateTime: return .OffsetDateTime(mOffsetDateTimeValue);
		case .LocalDateTime:  return .LocalDateTime(mLocalDateTimeValue);
		case .LocalDate:      return .LocalDate(mLocalDateValue);
		case .LocalTime:      return .LocalTime(mLocalTimeValue);
		default:
			Runtime.FatalError("Invalid TomlInputValue");
		}
	}

	public static implicit operator TomlInputValue(StringView value)
	{
		return TomlInputValue() { mKind = .String, mStringValue = value };
	}

	/// A String converts directly too (Beef does not chain String → StringView → TomlInputValue).
	public static implicit operator TomlInputValue(String value)
	{
		return TomlInputValue() { mKind = .String, mStringValue = value };
	}

	public static implicit operator TomlInputValue(int64 value)
	{
		return TomlInputValue() { mKind = .Integer, mIntValue = value };
	}

	public static implicit operator TomlInputValue(double value)
	{
		return TomlInputValue() { mKind = .Float, mFloatValue = value };
	}

	public static implicit operator TomlInputValue(bool value)
	{
		return TomlInputValue() { mKind = .Bool, mBoolValue = value };
	}

	// Dates and times are checked where they are made, but a value never set (`default`, month 0) is not:
	// it would be written as text that is no date.

	public static implicit operator TomlInputValue(TomlOffsetDateTime value)
	{
		Runtime.Assert(TomlDateRules.IsValidDate(value.mYear, value.mMonth, value.mDay), "Invalid date");
		Runtime.Assert(TomlDateRules.IsValidTime(value.mHour, value.mMinute, value.mSecond, value.mNanosecond), "Invalid time");
		Runtime.Assert(TomlDateRules.IsValidOffset(value.mOffsetMinutes), "Invalid UTC offset");
		return TomlInputValue() { mKind = .OffsetDateTime, mOffsetDateTimeValue = value };
	}

	public static implicit operator TomlInputValue(TomlLocalDateTime value)
	{
		Runtime.Assert(TomlDateRules.IsValidDate(value.mYear, value.mMonth, value.mDay), "Invalid date");
		Runtime.Assert(TomlDateRules.IsValidTime(value.mHour, value.mMinute, value.mSecond, value.mNanosecond), "Invalid time");
		return TomlInputValue() { mKind = .LocalDateTime, mLocalDateTimeValue = value };
	}

	public static implicit operator TomlInputValue(TomlLocalDate value)
	{
		Runtime.Assert(TomlDateRules.IsValidDate(value.mYear, value.mMonth, value.mDay), "Invalid date");
		return TomlInputValue() { mKind = .LocalDate, mLocalDateValue = value };
	}

	public static implicit operator TomlInputValue(TomlLocalTime value)
	{
		Runtime.Assert(TomlDateRules.IsValidTime(value.mHour, value.mMinute, value.mSecond, value.mNanosecond), "Invalid time");
		return TomlInputValue() { mKind = .LocalTime, mLocalTimeValue = value };
	}
}

/// Represents a TOML array. Items are non-owning TomlValues whose payloads live in the document store.
public class TomlArray
{
	private List<TomlValue> mItems ~ delete _;
	private bool mIsStatic; // true for arrays defined inline ([]), false for [[array]] created
	private TomlContainerMetadataContext mMetadataContext ~ delete _;
	/// @brief The owning document store. Its mSuppressAutoDirty is set while the parser fills it.
	internal TomlDocumentStore mStore;


	/// @brief Whether this is an array of tables (written as `[[header]]` blocks) rather than an ordinary
	/// `[...]` value array.
	public bool IsArrayOfTables => !mIsStatic;

	/// True for an ordinary `[...]` array, false for an array of tables.
	internal bool IsStatic
	{
		get => mIsStatic;
		set => mIsStatic = value;
	}

	/// Whether every element is a table: an array of tables can be given other values in code, and is then
	/// not written as `[[header]]` blocks. (Out of line, so that the writer's walk over a table's entries
	/// stays as small as without it; the elements are not copied.)
	[NoInline]
	internal bool HoldsOnlyTables()
	{
		TomlValue* items = mItems.Ptr;
		for (int i < mItems.Count)
		{
			if (!(items[i] case .Table))
				return false;
		}
		return true;
	}

	/// @brief Metadata context for style-preserving mode. Null in normal mode.
	internal TomlContainerMetadataContext MetadataContext
	{
		get => mMetadataContext;
		set => mMetadataContext = value;
	}

	internal this()
	{
		Init(0);
	}

	internal this(int capacity)
	{
		Init(capacity);
	}

	/// Arrays start with room for this many elements, appended to the list object. A small array (the
	/// common case in configs) then costs one heap allocation instead of the list plus buffers grown
	/// 4 → 8; larger ones grow as usual. (Placing the lists in the document arena instead was slower:
	/// fresh arena pages per document cost page faults that malloc's reused memory does not.)
	const int InitialCapacity = 8;

	private void Init(int capacity)
	{
		mItems = new List<TomlValue>(Math.Max(capacity, InitialCapacity));
		mIsStatic = false;
		mMetadataContext = null;
	}

	internal void Add(TomlValue value)
	{
		mItems.Add(value);

		// Auto node-ID allocation when metadata context exists.
		// During parsing, the store suppresses dirty marking to keep entries clean.
		if (mMetadataContext != null && mMetadataContext.mMetadata != null)
		{
			let nodeId = mMetadataContext.mMetadata.AllocateNodeId();
			mMetadataContext.AddItemNodeId(nodeId);
			if (!mStore.mSuppressAutoDirty)
			{
				MarkChildrenDirty();
				AdoptNeighborFormat(nodeId, value);
			}
			BindContainerMetadata(value);
		}
	}

	/// Nearby style: an element added in code takes the value format of the nearest earlier element of
	/// the same kind that has one (a new 0x2A among hex elements is written in hex). See
	/// TomlTable.AdoptNeighborFormat. Only with PreserveStyle metadata.
	private void AdoptNeighborFormat(TomlNodeId nodeId, TomlValue value)
	{
		let metadata = mMetadataContext.mMetadata;
		if (!metadata.CapturesStyle)
			return;
		for (int i = mItems.Count - 2; i >= 0; i--)
		{
			if (!mItems[i].HasSameStyleKind(value))
				continue;
			TomlNodeId siblingId;
			if (!mMetadataContext.TryGetItemNodeId(i, out siblingId))
				continue;
			let formatRef = metadata.GetNodeStyle(siblingId).mValueFormatRef;
			if (!formatRef.IsValid)
				continue;
			metadata.GetNodeStyle(nodeId).mValueFormatRef = formatRef;
			return;
		}
	}

	/// @brief Append a new store-backed sub-table to the array and return it.
	/// @return The new sub-table.
	public TomlTable AddTable()
	{
		TomlTable tbl = mStore.NewTable(.ArrayElement);
		Add(.Table(tbl));
		return tbl;
	}

	/// @brief Append a new store-backed sub-array to the array and return it.
	/// @return The new sub-array.
	public TomlArray AddArray()
	{
		TomlArray arr = mStore.NewArray();
		arr.IsStatic = true;
		Add(.Array(arr));
		return arr;
	}

	/// @brief Append a scalar value via implicit conversion (e.g., `arr.Add("hello")`, `arr.Add(42)`).
	/// @param value The value to append.
	public void Add(TomlInputValue value)
	{
		var slot = value;
		if (!slot.IsValid)
			Runtime.FatalError("Invalid TomlInputValue — use a valid scalar");
		Add(slot.Materialize(mStore));
	}

	/// @brief Replace the element at `index` with a new store-backed table and return it.
	/// @param index The element index.
	/// @return The new table.
	public TomlTable SetTable(int index)
	{
		TomlTable tbl = mStore.NewTable(.ArrayElement);
		TomlValue val = .Table(tbl);
		mItems[index] = val;
		MarkItemDirty(index);
		BindContainerMetadata(val);
		return tbl;
	}

	/// @brief Replace the element at `index` with a new store-backed array and return it.
	/// @param index The element index.
	/// @return The new array.
	public TomlArray SetArray(int index)
	{
		TomlArray arr = mStore.NewArray();
		arr.IsStatic = true;
		TomlValue val = .Array(arr);
		mItems[index] = val;
		MarkItemDirty(index);
		BindContainerMetadata(val);
		return arr;
	}

	/// @brief Remove the element at the given index.
	/// @param index The element index to remove.
	public void RemoveAt(int index)
	{
		mItems.RemoveAt(index);
		if (mMetadataContext != null)
			mMetadataContext.RemoveItemNodeId(index);
		MarkChildrenDirty();
	}

	/// @brief Remove all elements from the array.
	public void Clear()
	{
		mItems.Clear();
		if (mMetadataContext != null)
			mMetadataContext.ClearItemNodeIds();
		MarkChildrenDirty();
	}

	/// Bind metadata context to inserted container values (tables/arrays).
	private void BindContainerMetadata(TomlValue val)
	{
		if (mMetadataContext == null || mMetadataContext.mMetadata == null)
			return;
		switch (val)
		{
		case .Table(let tbl):
			if (tbl != null && tbl.MetadataContext == null)
			{
				let nid = mMetadataContext.mMetadata.AllocateNodeId();
				tbl.MetadataContext = new TomlContainerMetadataContext(mMetadataContext.mMetadata, nid, false);
			}
		case .Array(let arr):
			if (arr != null && arr.MetadataContext == null)
			{
				let nid = mMetadataContext.mMetadata.AllocateNodeId();
				arr.MetadataContext = new TomlContainerMetadataContext(mMetadataContext.mMetadata, nid, true);
			}
		default:
		}
	}

	public int Count => mItems.Count;

	/// @brief Iterate the elements in order: `for (let value in array) { if (value.IsTable) ... }`.
	/// Each value borrows document-owned storage. Assigning elements while iterating is fine; adding or
	/// removing elements is not (it is a fatal error).
	/// @return An enumerator of TomlValue.
	public TomlArrayEnumerator GetEnumerator()
	{
		return .(this);
	}

	/// @brief Get the value at the given index, for reading elements of any type (e.g. when walking a document).
	/// The returned TomlValue borrows document-owned storage. Prefer the typed TryGet* methods when the type is known.
	/// @param index The element index.
	/// @return The element value.
	public TomlValue GetValueAt(int index)
	{
		return mItems[index];
	}

	/// @brief Set the comment lines written above the element at `index`. Separate lines with '\n', omit
	/// the '#'; an empty comment removes them. Elements with comments are written one per line. For an
	/// array-of-tables element this is its `[[header]]` comment.
	/// @param index The element index.
	/// @param comment The comment text without '#' markers.
	/// @return False if the document has no PreserveStyle metadata, the index is out of range, or the text
	/// contains control characters other than tab and '\n'.
	public bool SetComment(int index, StringView comment)
	{
		if (TryGetElementTable(index, let element))
			return element.SetHeaderComment(comment);
		let metadata = CommentTarget(index, let nodeId);
		return metadata != null && metadata.SetLeadingCommentText(nodeId, comment);
	}

	/// @brief Set the comment written after the element at `index` (after its comma). An empty comment
	/// removes it. For an array-of-tables element this is its `[[header]]` line's comment.
	/// @param index The element index.
	/// @param comment The comment text without the '#' marker. Must be a single line.
	/// @return False under the same conditions as SetComment, or if the comment contains a newline.
	public bool SetTrailingComment(int index, StringView comment)
	{
		if (TryGetElementTable(index, let element))
			return element.SetHeaderTrailingComment(comment);
		let metadata = CommentTarget(index, let nodeId);
		return metadata != null && metadata.SetTrailingCommentText(nodeId, comment);
	}

	/// @brief Get the comment lines above the element at `index`, joined with '\n'.
	/// @param index The element index.
	/// @param outComment Receives the comment text (appended).
	/// @return True if the element has a leading comment.
	public bool TryGetComment(int index, String outComment)
	{
		if (TryGetElementTable(index, let element))
			return element.TryGetHeaderComment(outComment);
		let metadata = CommentTarget(index, let nodeId);
		return metadata != null && metadata.TryGetLeadingCommentText(nodeId, outComment);
	}

	/// @brief Get the comment after the element at `index`.
	/// @param index The element index.
	/// @param outComment Receives the comment text (appended).
	/// @return True if the element has a trailing comment.
	public bool TryGetTrailingComment(int index, String outComment)
	{
		if (TryGetElementTable(index, let element))
			return element.TryGetHeaderTrailingComment(outComment);
		let metadata = CommentTarget(index, let nodeId);
		return metadata != null && metadata.TryGetTrailingCommentText(nodeId, outComment);
	}

	/// An array-of-tables element, whose comments belong to its own [[header]] line.
	private bool TryGetElementTable(int index, out TomlTable element)
	{
		element = null;
		if (mIsStatic || index < 0 || index >= mItems.Count || !mItems[index].IsTable)
			return false;
		element = mItems[index].AsTable;
		return true;
	}

	/// The sidecar and node for comments on the element at `index`; null without PreserveStyle metadata.
	private TomlDocumentMetadata CommentTarget(int index, out TomlNodeId nodeId)
	{
		nodeId = .Invalid;
		let metadata = mMetadataContext?.mMetadata;
		if (metadata == null || !metadata.CapturesStyle || index < 0 || index >= mItems.Count)
			return null;
		if (!mMetadataContext.TryGetItemNodeId(index, out nodeId))
			return null;
		return metadata;
	}

	/// @brief Where the element at `index` appeared in the source: the start of the value, or of its
	/// `[[header]]` for an array-of-tables element. Requires a document read with Positions or PreserveStyle.
	/// @param index The element index.
	/// @param range Receives the 1-based line and column, byte offset, and length.
	/// @return True if a source position is known.
	public bool TryGetSourceRange(int index, out TomlSourceRange range)
	{
		range = default;
		if (index < 0 || index >= mItems.Count)
			return false;
		if (mItems[index] case .Table(let element) && element.Origin == .ArrayElement)
			return element.TryGetHeaderSourceRange(out range);
		if (mMetadataContext == null)
			return false;
		TomlNodeId nodeId;
		if (!mMetadataContext.TryGetItemNodeId(index, out nodeId))
			return false;
		return mMetadataContext.mMetadata != null && mMetadataContext.mMetadata.TryGetSourceRange(nodeId, out range);
	}

	/// @brief Build an error about the element at `index` for your own validation, located where it
	/// appeared in the source: `ports.MakeError(2, "must be below 65536")` prints (via ToString) as
	/// `config.toml:4:18: [2]: must be below 65536`. Needs a document read with Positions or
	/// PreserveStyle for a position.
	/// @param index The element index.
	/// @param message What is wrong with it.
	/// @return An error of kind InvalidValue.
	public TomlParseError MakeError(int index, StringView message)
	{
		TryGetSourceRange(index, var range);
		return TomlErrors.Located(.InvalidValue, scope $"[{index}]: {message}", range);
	}

	/// @brief Read a String value at the given index.
	/// @param index The element index.
	/// @param value On success, the string value.
	/// @return True if the element is a String.
	public bool TryGetString(int index, out StringView value)
	{
		if (mItems[index].TryGetString(out value))
			return true;
		value = default;
		return false;
	}

	/// @brief Read an Integer value at the given index.
	/// @param index The element index.
	/// @param value On success, the integer value.
	/// @return True if the element is an Integer.
	public bool TryGetInteger(int index, out int64 value)
	{
		if (mItems[index].TryGetInteger(out value))
			return true;
		value = default;
		return false;
	}

	/// @brief Read a Float value at the given index.
	/// @param index The element index.
	/// @param value On success, the float value.
	/// @return True if the element is a Float.
	public bool TryGetFloat(int index, out double value)
	{
		if (mItems[index].TryGetFloat(out value))
			return true;
		value = default;
		return false;
	}

	/// @brief Read a Bool value at the given index.
	/// @param index The element index.
	/// @param value On success, the boolean value.
	/// @return True if the element is a Bool.
	public bool TryGetBool(int index, out bool value)
	{
		if (mItems[index].TryGetBool(out value))
			return true;
		value = default;
		return false;
	}

	/// @brief Read an OffsetDateTime value at the given index.
	/// @param index The element index.
	/// @param value On success, the offset date-time value.
	/// @return True if the element is an OffsetDateTime.
	public bool TryGetOffsetDateTime(int index, out TomlOffsetDateTime value)
	{
		if (mItems[index].TryGetOffsetDateTime(out value))
			return true;
		value = default;
		return false;
	}

	/// @brief Read a LocalDateTime value at the given index.
	/// @param index The element index.
	/// @param value On success, the local date-time value.
	/// @return True if the element is a LocalDateTime.
	public bool TryGetLocalDateTime(int index, out TomlLocalDateTime value)
	{
		if (mItems[index].TryGetLocalDateTime(out value))
			return true;
		value = default;
		return false;
	}

	/// @brief Read a LocalDate value at the given index.
	/// @param index The element index.
	/// @param value On success, the local date value.
	/// @return True if the element is a LocalDate.
	public bool TryGetLocalDate(int index, out TomlLocalDate value)
	{
		if (mItems[index].TryGetLocalDate(out value))
			return true;
		value = default;
		return false;
	}

	/// @brief Read a LocalTime value at the given index.
	/// @param index The element index.
	/// @param value On success, the local time value.
	/// @return True if the element is a LocalTime.
	public bool TryGetLocalTime(int index, out TomlLocalTime value)
	{
		if (mItems[index].TryGetLocalTime(out value))
			return true;
		value = default;
		return false;
	}

	/// @brief Read a Table reference at the given index.
	/// @param index The element index.
	/// @param value On success, the table reference.
	/// @return True if the element is a Table.
	public bool TryGetTable(int index, out TomlTable value)
	{
		if (mItems[index].TryGetTable(out value))
			return true;
		value = default;
		return false;
	}

	/// @brief Read an Array reference at the given index.
	/// @param index The element index.
	/// @param value On success, the array reference.
	/// @return True if the element is an Array.
	public bool TryGetArray(int index, out TomlArray value)
	{
		if (mItems[index].TryGetArray(out value))
			return true;
		value = default;
		return false;
	}

	/// @brief Assign a scalar value at the given index. Accepts strings, integers, floats, bools,
	/// and date/time types via implicit conversion.
	/// @param index The element index.
	/// @param value The value to assign.
	public TomlInputValue this[int index]
	{
		internal get
		{
			Runtime.FatalError("Internal: use GetValueAt(int) or typed TryGet* methods for reading");
		}
		set
		{
			var slot = value;
			if (!slot.IsValid)
				Runtime.FatalError("Invalid TomlInputValue — use a valid scalar");
			// Assigning an equal value keeps the element clean (and its original token reusable)
			if (slot.Matches(mItems[index]))
				return;
			TomlValue stored = slot.Materialize(mStore);
			mItems[index] = stored;
			MarkItemDirty(index);
			BindContainerMetadata(stored);
		}
	}

	/// @brief Deep-copy this array and its elements into the given store.
	/// @param store The store to allocate into.
	/// @return A store-owned copy.
	internal TomlArray CloneInto(TomlDocumentStore store)
	{
		TomlArray result = store.NewArray(mItems.Count);
		result.mIsStatic = mIsStatic;
		for (int i = 0; i < mItems.Count; i++)
			result.Add(mItems[i].CloneInto(store));
		return result;
	}

	// ================================================================
	// Dirty tracking helpers
	// ================================================================

	/// Mark a specific array element as dirty in the metadata context.
	internal void MarkItemDirty(int index)
	{
		if (mMetadataContext != null && mMetadataContext.mMetadata != null)
		{
			if (mMetadataContext.TryGetItemNodeId(index, let nodeId) && nodeId.IsValid)
			{
				let style = mMetadataContext.mMetadata.GetNodeStyle(nodeId);
				if (style != null)
					style.mDirtyFlags |= .Value;
			}
		}
	}

	/// Mark the container as having changed children. Call after programmatic insert/remove.
	internal void MarkChildrenDirty()
	{
		if (mMetadataContext != null && mMetadataContext.mMetadata != null && mMetadataContext.mNodeId.IsValid)
		{
			let style = mMetadataContext.mMetadata.GetNodeStyle(mMetadataContext.mNodeId);
			if (style != null)
				style.mDirtyFlags |= .Children;
		}
	}
}

/// @brief Enumerates a TomlArray's elements in order (see TomlArray.GetEnumerator).
public struct TomlArrayEnumerator : IEnumerator<TomlValue>
{
	private TomlArray mArray;
	private int mIndex;
	private int mCount;

	internal this(TomlArray array)
	{
		mArray = array;
		mIndex = 0;
		mCount = array.Count;
	}

	/// @brief Advance to the next element.
	/// @return The next element, or .Err when the iteration is finished.
	public Result<TomlValue> GetNext() mut
	{
		if (mArray.Count != mCount)
			Runtime.FatalError("TomlArray modified (elements added or removed) during iteration");
		if (mIndex >= mCount)
			return .Err;
		return mArray.GetValueAt(mIndex++);
	}
}
