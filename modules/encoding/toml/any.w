// Copyright(C) 2021-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

// AnyKind is the kind of value an `Any` contains.
pub enum AnyKind {
	null
	string
	bool
	f32
	f64
	i64
	int
	u64
	date
	time
	date_time
	array
	map
}

// Any is any TOML value: the builtin types `json2.Any` has in V, plus `DateTime`, `Date` and `Time`.
// `text` contains the value of `.string`, `.date`, `.time` and `.date_time` kinds.
pub struct Any {
	kind        AnyKind
	text        string
	bool_value  bool
	f32_value   f32
	f64_value   f64
	i64_value   i64
	int_value   int
	u64_value   u64
	array_value []Any
	map_value   #[string]Any
}

// string returns `a` as a string.
pub fn (a &Any) string(al mem.Allocator) string {
	match a.kind {
		.string, .date, .time, .date_time { return a.text.clone(al) }
		.null { return 'null'.clone(al) }
		.array, .map { return a.to_toml(al) }
		else { return a.to_toml(al) }
	}
}

// to_toml returns `a` as a TOML encoded value.
pub fn (a &Any) to_toml(al mem.Allocator) string {
	match a.kind {
		.map { return a.map_value.to_inline_toml(al) }
		.array { return a.array_value.to_toml(al) }
		.bool { return a.bool_value.str(al) }
		.f32 { return a.f32_value.str(al) }
		.f64 { return a.f64_value.str(al) }
		.i64 { return a.i64_value.str(al) }
		.int { return a.int_value.str(al) }
		.u64 { return a.u64_value.str(al) }
		.string { return '"${a.text}"'@(al) }
		.date, .time, .date_time { return a.text.clone(al) }
		.null { return 'null'.clone(al) }
	}
	return ''
}

// int returns `a` as a 32-bit integer.
pub fn (a &Any) int() int {
	match a.kind {
		.int { return a.int_value }
		.i64 { return int(a.i64_value) }
		.f32 { return int(a.f32_value) }
		.f64 { return int(a.f64_value) }
		.bool { return if a.bool_value { 1 } else { 0 } }
		else { return 0 }
	}
}

// i64 returns `a` as a 64-bit integer.
pub fn (a &Any) i64() i64 {
	match a.kind {
		.i64 { return a.i64_value }
		.int { return i64(a.int_value) }
		.f32 { return i64(a.f32_value) }
		.f64 { return i64(a.f64_value) }
		.bool { return if a.bool_value { i64(1) } else { i64(0) } }
		else { return 0 }
	}
}

// u64 returns `a` as a 64-bit unsigned integer.
pub fn (a &Any) u64() u64 {
	match a.kind {
		.u64 { return a.u64_value }
		.int { return u64(a.int_value) }
		.i64 { return u64(a.i64_value) }
		.f32 { return u64(a.f32_value) }
		.f64 { return u64(a.f64_value) }
		.bool { return if a.bool_value { u64(1) } else { u64(0) } }
		else { return 0 }
	}
}

// f32 returns `a` as a 32-bit float.
pub fn (a &Any) f32() f32 {
	match a.kind {
		.f32 { return a.f32_value }
		.int { return f32(a.int_value) }
		.i64 { return f32(a.i64_value) }
		.f64 { return f32(a.f64_value) }
		else { return 0.0 }
	}
}

// f64 returns `a` as a 64-bit float.
pub fn (a &Any) f64() f64 {
	match a.kind {
		.f64 { return a.f64_value }
		.int { return f64(a.int_value) }
		.i64 { return f64(a.i64_value) }
		.f32 { return f64(a.f32_value) }
		else { return 0.0 }
	}
}

// array returns `a` as an array.
// A map returns its values, any other kind an array with `a` as the only element.
pub fn (a &Any) array() []Any {
	if a.kind == .array {
		return a.array_value
	}
	arr := []Any{}
	if a.kind == .map {
		for _, v in a.map_value {
			arr << v
		}
		return arr
	}
	arr << *a
	return arr
}

// as_map returns `a` as a map (TOML table).
// An array returns its elements keyed by index, any other kind a map with `a` keyed by `'0'`.
pub fn (a &Any) as_map() #[string]Any {
	if a.kind == .map {
		return a.map_value
	}
	mp := #[string]Any{}
	if a.kind == .array {
		for i, fi in a.array_value {
			mp['${i}'] = fi
		}
		return mp
	}
	mp['0'] = *a
	return mp
}

// bool returns `a` as a boolean.
pub fn (a &Any) bool() bool {
	match a.kind {
		.bool { return a.bool_value }
		.string { return a.text.bool() }
		else { return false }
	}
}

// date returns `a` as a `toml.Date`.
pub fn (a &Any) date() Date {
	if a.kind == .date {
		return Date{
			date: a.text
		}
	}
	return Date{}
}

// time returns `a` as a `toml.Time`.
pub fn (a &Any) time() Time {
	if a.kind == .time {
		return Time{
			time: a.text
		}
	}
	return Time{}
}

// datetime returns `a` as a `toml.DateTime`.
pub fn (a &Any) datetime() DateTime {
	if a.kind == .date_time {
		return DateTime{
			datetime: a.text
		}
	}
	return DateTime{}
}

// default_to returns `value` if `a` is `null`, otherwise `a`.
// It can be used to set default values for missing keys: `toml_doc.value('wrong.key').default_to(123).int()`.
pub fn (a &Any) default_to(value Any) Any {
	if a.kind == .null {
		return value
	}
	return *a
}

// value returns the value of `key` in the map, or `null`.
// See `Any.value` for the query syntax.
pub fn (m #[string]Any) value(key string) Any {
	a := Any{
		kind:      .map
		map_value: m
	}
	return a.value(key)
}

// as_strings returns the values of the map as strings.
pub fn (m #[string]Any) as_strings(al mem.Allocator) #[string]string {
	result := #[string]string{@allocator: al}
	for k, v in m {
		result[k] = v.string(al)
	}
	return result
}

fn toml_key(k string) string {
	if k.contains(' ') {
		return '"${k}"'@temp
	}
	return k
}

// to_toml returns the map as TOML encoded text.
pub fn (m #[string]Any) to_toml(al mem.Allocator) string {
	sb := strings.new_builder(64, context.temp_allocator)
	i := 0
	for k, v in m {
		if i > 0 {
			sb.write_u8(`\n`)
		}
		sb.write_string(toml_key(k))
		sb.write_string(' = ')
		sb.write_string(v.to_toml(context.temp_allocator))
		i++
	}
	return sb.clone(al)
}

// to_inline_toml returns the map as an inline table encoded TOML string.
pub fn (m #[string]Any) to_inline_toml(al mem.Allocator) string {
	sb := strings.new_builder(64, context.temp_allocator)
	sb.write_u8(`{`)
	i := 1
	for k, v in m {
		sb.write_u8(` `)
		sb.write_string(toml_key(k))
		sb.write_string(' = ')
		sb.write_string(v.to_toml(context.temp_allocator))
		if i < m.len {
			sb.write_u8(`,`)
		}
		i++
	}
	sb.write_string(' }')
	return sb.clone(al)
}

// value returns the value of `key` in the array, or `null`.
// See `Any.value` for the query syntax. The array can be queried with `[0].b[1].[2]`.
pub fn (a []Any) value(key string) Any {
	arr := Any{
		kind:        .array
		array_value: a
	}
	return arr.value(key)
}

// as_strings returns the elements of the array as strings.
pub fn (a []Any) as_strings(al mem.Allocator) []string {
	sa := []string{cap: a.len, @allocator: al}
	for any in a {
		sa << any.string(al)
	}
	return sa
}

// to_toml returns the array as TOML encoded text.
pub fn (a []Any) to_toml(al mem.Allocator) string {
	sb := strings.new_builder(64, context.temp_allocator)
	sb.write_string('[\n')
	for i, any in a {
		if i > 0 {
			sb.write_string(',\n')
		}
		sb.write_string('  ')
		sb.write_string(any.to_toml(context.temp_allocator))
	}
	sb.write_string('\n]')
	return sb.clone(al)
}

// value returns the value of `key` in `a`, or `null`.
// `key` supports a small query syntax:
// maps can be queried in "dotted" form e.g. `a.b.c`,
// quoted keys are supported as `a."b.c"` or `a.'b.c'` and
// arrays can be queried with `a[0].b[1].[2]`.
pub fn (a &Any) value(key string) Any {
	key_split := parse_dotted_key(key, context.temp_allocator) or { return null }
	return a.value_(*a, key_split)
}

// value_opt returns the value of `key` in `a`,
// or an error if the key is not valid or there is no value for the key.
pub fn (a &Any) value_opt(key string) !Any {
	key_split := parse_dotted_key(key, context.temp_allocator) or { return error('invalid dotted key') }
	x := a.value_(*a, key_split)
	if x.kind == .null {
		return error('no value for key')
	}
	return x
}

// value_ returns the value found at `key` in `value`.
fn (a &Any) value_(value Any, key []string) Any {
	if key.len == 0 {
		return null
	}
	any_value := null
	array_key := parse_array_key(key[0])
	if array_key.key == '' {
		if value.kind != .array || array_key.index < 0 || array_key.index >= value.array_value.len {
			return null
		}
		any_value = value.array_value[array_key.index]
	}
	if value.kind == .map {
		if array_key.key !in value.map_value {
			return null
		}
		any_value = value.map_value[array_key.key]
		if array_key.index > -1 {
			if any_value.kind != .array || array_key.index >= any_value.array_value.len {
				return null
			}
			any_value = any_value.array_value[array_key.index]
		}
	}
	if key.len <= 1 {
		return any_value
	}
	if any_value.kind == .map || any_value.kind == .array {
		rest := []string{cap: key.len - 1, @allocator: context.temp_allocator}
		for i in 1..key.len {
			rest << key[i]
		}
		return a.value_(any_value, rest)
	}
	return value
}

// reflect returns `defaults` with the fields set to the values of the 1st level keys of the same name.
// A field can be mapped to another key with `@[toml: 'key']` and skipped with `@[skip]`.
pub fn (a &Any) reflect(defaults $T) T {
	reflected := defaults
	decode_struct(*a, &reflected)
	return reflected
}
