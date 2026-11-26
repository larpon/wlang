// Copyright(C) 2021-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strconv
$import strings
$import encoding.toml.input
$import encoding.toml.token

// Root is the root structure of any parsed TOML text snippet or file.
pub struct Root {
	input    input.Config // user input configuration
	comments []Comment
	table    Value
}

// str returns the string representation of the root node.
pub fn (r &Root) str(a mem.Allocator) string {
	table_str := r.table.str()
	defer {
		table_str.free()
	}
	return 'Root{\n  input:  ${r.input.text}${r.input.file_path}\n  table:  ${table_str}\n}'@(a)
}

// ValueKind is the kind of a `Value`.
pub enum ValueKind {
	null
	bool
	number
	quoted
	date
	time
	date_time
	array
	table
}

// Table contains the key/value pairs of a TOML table, in insertion order.
// A table without any of the `is_` flags set is implicitly created by a table header like `[a.b]` for `a`.
pub struct Table {
	values      #[string]Value
	is_explicit bool // defined by a table header (`[a]`) or as an array of tables entry (`[[a]]`)
	is_dotted   bool // defined by a dotted key (`a.b = 1` for `a`)
	is_inline   bool // defined by an inline table (`a = { b = 1 }`), can not be extended
}

// Array contains the values of a TOML array.
pub struct Array {
	values         []Value
	is_table_array bool // defined by array of tables headers (`[[a]]`), can be appended to
}

// Value is any value found in a TOML document.
// Scalar values have their source literal in `text`. Tables and arrays are shared by reference.
pub struct Value {
	kind         ValueKind
	text         string
	pos          token.Pos
	quote        u8 // quote character of `.quoted` values
	is_multiline bool // `.quoted` value delimited by triple quotes
	table        &Table
	array        &Array
}

// make_table returns an empty `.table` value.
pub fn make_table(a mem.Allocator) Value {
	alloc := __pick_allocator(a, context.@allocator)
	return Value{
		kind:  .table
		table: &Table{
			values:     #[string]Value{@allocator: alloc}
			@allocator: alloc
		}
	}
}

// make_array returns an empty `.array` value.
pub fn make_array(a mem.Allocator) Value {
	alloc := __pick_allocator(a, context.@allocator)
	return Value{
		kind:  .array
		array: &Array{
			values:     []Value{@allocator: alloc}
			@allocator: alloc
		}
	}
}

// to_value returns `t` as a `.table` value.
pub fn (t &Table) to_value() Value {
	return Value{
		kind:  .table
		table: t
	}
}

// str returns the value in JSON-like format for easier debugging.
pub fn (v &Value) str(a mem.Allocator) string {
	match v.kind {
		.quoted, .date, .date_time, .time {
			return '"${v.text}"'@(a)
		}
		.table {
			sb := strings.new_builder(64, context.temp_allocator)
			sb.write_string('{')
			i := 0
			for key, val in v.table.values {
				if i > 0 {
					sb.write_string(',')
				}
				val_str := val.str(context.temp_allocator)
				sb.write_string(' "${key}": ${val_str}'@temp)
				i++
			}
			sb.write_string(' }')
			return sb.clone(__pick_allocator(a, context.@allocator))
		}
		.array {
			sb := strings.new_builder(64, context.temp_allocator)
			sb.write_string('[')
			for i, val in v.array.values {
				if i > 0 {
					sb.write_string(',')
				}
				val_str := val.str(context.temp_allocator)
				sb.write_string(' ${val_str}'@temp)
			}
			sb.write_string(' ]')
			return sb.clone(__pick_allocator(a, context.@allocator))
		}
		else {
			return v.text.clone(a)
		}
	}
}

// Comment is a TOML comment (`# This is a comment`).
pub struct Comment {
	text string
	pos  token.Pos
}

// KeyKind is the kind of a `Key`.
pub enum KeyKind {
	null
	bare
	bool
	number
	quoted
}

// Key is any key found in a TOML document.
pub struct Key {
	kind         KeyKind
	text         string
	pos          token.Pos
	quote        u8
	is_multiline bool
}

// str returns the text of the key.
pub fn (k &Key) str(a mem.Allocator) string {
	return k.text.clone(a)
}

// Quoted is a TOML quoted type (`"quoted-key" = "I'm a quoted value"`).
// Quoted types can appear both as keys and values in TOML documents.
pub struct Quoted {
	text         string
	pos          token.Pos
	is_multiline bool
	quote        u8
}

// to_value returns `q` as a `Value`.
pub fn (q &Quoted) to_value() Value {
	return Value{
		kind:         .quoted
		text:         q.text
		pos:          q.pos
		quote:        q.quote
		is_multiline: q.is_multiline
	}
}

// to_key returns `q` as a `Key`.
pub fn (q &Quoted) to_key() Key {
	return Key{
		kind:         .quoted
		text:         q.text
		pos:          q.pos
		quote:        q.quote
		is_multiline: q.is_multiline
	}
}

// Bare is a TOML bare type (`bare_key = ...`).
// Bare types can appear only as keys in TOML documents.
pub struct Bare {
	text string
	pos  token.Pos
}

// Bool is a TOML boolean type (`... = true`).
// Bool types can appear only as values. Keys named `true` or `false` are bare keys.
pub struct Bool {
	text string
	pos  token.Pos
}

// Number is a TOML number type (`25 = 5e2`).
// Number can be integers, floats, infinite, NaN, have exponents (`5e2`) and be sign prefixed (`+2`).
pub struct Number {
	text string
	pos  token.Pos
}

// make_number returns the `Number` of value `v`.
pub fn make_number(v &Value) Number {
	return Number{
		text: v.text
		pos:  v.pos
	}
}

// i64 returns `n` as an `i64` value, or `0` if it is not an integer.
pub fn (n &Number) i64() i64 {
	return number_i64(n.text)
}

// f64 returns `n` as an `f64` value.
pub fn (n &Number) f64() f64 {
	return number_f64(n.text)
}

// i64 returns the number `v` as an `i64` value, or `0` if it is not an integer.
pub fn (v &Value) i64() i64 {
	return number_i64(v.text)
}

// f64 returns the number `v` as an `f64` value.
pub fn (v &Value) f64() f64 {
	return number_f64(v.text)
}

fn number_i64(text string) i64 {
	base := 10
	digits_start := 0
	if text.starts_with('0x') {
		base = 16
		digits_start = 2
	} else if text.starts_with('0o') {
		base = 8
		digits_start = 2
	} else if text.starts_with('0b') {
		base = 2
		digits_start = 2
	}
	digits := strings.new_builder(int(text.len), context.temp_allocator)
	for i in digits_start..int(text.len) {
		if text[i] != `_` {
			digits.write_u8(text[i])
		}
	}
	return strconv.common_parse_int(digits.str_view(), base, 64, true, true) or { i64(0) }
}

fn number_f64(text string) f64 {
	sans_underscores := text.replace('_', '', context.temp_allocator)
	return sans_underscores.f64()
}

// Date is a TOML date type (`YYYY-MM-DD`).
pub struct Date {
	text string
	pos  token.Pos
}

// Time is a TOML time type (`HH:MM:SS.milli`).
pub struct Time {
	text   string
	offset int
	pos    token.Pos
}

// DateTime is a TOML date-time type (`YYYY-MM-DDTHH:MM:SS.milli`).
pub struct DateTime {
	text string
	pos  token.Pos
	date Date
	time Time
}

// EOF is the end of the TOML document.
pub struct EOF {
	pos token.Pos
}
