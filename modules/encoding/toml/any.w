// Copyright(C) 2021-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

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

// Any is any TOML value.
// Methods with a `mem.Allocator` parameter return memory allocated by it, the other methods allocate nothing.
pub struct Any {
	kind        AnyKind
	text_value  string // text of `.string`, `.date`, `.time` and `.date_time` values
	bool_value  bool
	f32_value   f32
	f64_value   f64
	i64_value   i64
	int_value   int
	u64_value   u64
	array_value []Any
	map_value   #[string]Any
}

// clone returns a copy of `a` and all values in it allocated by `al`, freed with `Any.free`.
pub fn (a &Any) clone(al mem.Allocator) Any {
	alloc := __pick_allocator(al, context.@allocator)
	copy := *a
	if a.text_value.len > 0 {
		copy.text_value = a.text_value.clone(alloc)
	}
	copy.array_value = []Any{cap: a.array_value.len, @allocator: alloc}
	for item in a.array_value {
		copy.array_value << item.clone(alloc)
	}
	copy.map_value = #[string]Any{@allocator: alloc}
	for k, v in a.map_value {
		copy.map_value[k.clone(alloc)] = v.clone(alloc)
	}
	return copy
}

// free frees `a` and all values in it, allocated by `al` with `Any.clone`, `to_any` or `decode`.
// NOTE: values of a `Doc` are freed with `Doc.free`.
pub fn (a &Any) free(al mem.Allocator) {
	alloc := __pick_allocator(al, context.@allocator)
	for i in 0..a.array_value.len {
		a.array_value[i].free(alloc)
	}
	a.array_value.free()
	for k, v in a.map_value {
		v.free(alloc)
		alloc.free(k.str)
	}
	a.map_value.free()
	if a.text_value.len > 0 {
		alloc.free(a.text_value.str)
	}
	*a = null
}

// string returns `a` as a new string allocated by `al`.
// Arrays and tables are returned as TOML text.
pub fn (a &Any) string(al mem.Allocator) string {
	match a.kind {
		.string, .date, .time, .date_time { return a.text_value.clone(al) }
		.null { return 'null'.clone(al) }
		else { return a.to_toml(al) }
	}
}

// to_toml returns `a` as TOML text allocated by `al`.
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
		.string { return '"${a.text_value}"'@(al) }
		.date, .time, .date_time { return a.text_value.clone(al) }
		.null { return 'null'.clone(al) }
	}
	return ''
}

// text returns a view of the text of `a`, or `''` if `a` is not a string, date or time.
pub fn (a &Any) text() string {
	match a.kind {
		.string, .date, .time, .date_time { return a.text_value }
		else { return '' }
	}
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

// bool returns `a` as a boolean.
pub fn (a &Any) bool() bool {
	match a.kind {
		.bool { return a.bool_value }
		.string { return a.text_value.bool() }
		else { return false }
	}
}

// array returns a view of the elements of array `a`, or an empty array for other kinds.
pub fn (a &Any) array() []Any {
	if a.kind == .array {
		return a.array_value
	}
	return []Any{}
}

// as_map returns a view of the table `a`, or an empty map for other kinds.
pub fn (a &Any) as_map() #[string]Any {
	if a.kind == .map {
		return a.map_value
	}
	return #[string]Any{}
}

// date returns a view of `a` as a `toml.Date`, or an empty `Date` for other kinds.
pub fn (a &Any) date() Date {
	if a.kind == .date {
		return Date{
			date: a.text_value
		}
	}
	return Date{}
}

// time returns a view of `a` as a `toml.Time`, or an empty `Time` for other kinds.
pub fn (a &Any) time() Time {
	if a.kind == .time {
		return Time{
			time: a.text_value
		}
	}
	return Time{}
}

// datetime returns a view of `a` as a `toml.DateTime`, or an empty `DateTime` for other kinds.
pub fn (a &Any) datetime() DateTime {
	if a.kind == .date_time {
		return DateTime{
			datetime: a.text_value
		}
	}
	return DateTime{}
}

// default_to returns `value` if `a` is `null`, otherwise `a`.
// It can be used to set default values for missing keys: `toml_doc.value('wrong.key').default_to(value).int()`.
pub fn (a &Any) default_to(value Any) Any {
	if a.kind == .null {
		return value
	}
	return *a
}

// value returns a view of the value of `key` in the map, or `null`.
// See `Any.value` for the query syntax.
pub fn (m #[string]Any) value(key string) Any {
	pos := 0
	part := next_key_part(key, &pos) or { return null }
	if part.kind != .name || part.name !in m {
		return null
	}
	return find_from(m[part.name], key, pos) or { null }
}

// as_strings returns the values of the map as strings, the map, keys and strings are allocated by `al`.
pub fn (m #[string]Any) as_strings(al mem.Allocator) #[string]string {
	alloc := __pick_allocator(al, context.@allocator)
	result := #[string]string{@allocator: alloc}
	for k, v in m {
		result[k.clone(alloc)] = v.string(alloc)
	}
	return result
}

fn toml_key(k string) string {
	if k.contains(' ') {
		return '"${k}"'@temp
	}
	return k
}

// to_toml returns the map as TOML text allocated by `al`.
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
	return sb.clone(__pick_allocator(al, context.@allocator))
}

// to_inline_toml returns the map as an inline table TOML text allocated by `al`.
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
	return sb.clone(__pick_allocator(al, context.@allocator))
}

// value returns a view of the value of `key` in the array, or `null`.
// See `Any.value` for the query syntax. The array can be queried with `[0].b[1].[2]`.
pub fn (a []Any) value(key string) Any {
	arr := Any{
		kind:        .array
		array_value: a
	}
	return find_from(arr, key, 0) or { null }
}

// as_strings returns the elements of the array as strings, the array and strings are allocated by `al`.
pub fn (a []Any) as_strings(al mem.Allocator) []string {
	alloc := __pick_allocator(al, context.@allocator)
	sa := []string{cap: a.len, @allocator: alloc}
	for any in a {
		sa << any.string(alloc)
	}
	return sa
}

// to_toml returns the array as TOML text allocated by `al`.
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
	return sb.clone(__pick_allocator(al, context.@allocator))
}

// value returns a view of the value of `key` in `a`, or `null`.
// `key` supports a small query syntax:
// maps can be queried in "dotted" form e.g. `a.b.c`,
// quoted keys are supported as `a."b.c"` or `a.'b.c'` and
// arrays can be queried with `a[0].b[1].[2]`.
pub fn (a &Any) value(key string) Any {
	return find_from(*a, key, 0) or { null }
}

// value_opt returns a view of the value of `key` in `a`, see `value`, or an error if there is no value for `key`.
pub fn (a &Any) value_opt(key string) !Any {
	value := find_from(*a, key, 0) or { return error('toml: no value for key `${key}`'@error) }
	return value
}

enum KeyPartKind {
	end
	name
	index
}

struct KeyPart {
	kind  KeyPartKind
	name  string // a view of the key text
	index int
}

// next_key_part returns part of query `key` at byte `*pos` and moves `*pos` after it, or `none` if it is not valid.
fn next_key_part(key string, pos &int) ?KeyPart {
	n := int(key.len)
	i := *pos
	for i < n && key.str[i] == `.` {
		i++
	}
	if i >= n {
		*pos = i
		return KeyPart{}
	}
	c := key.str[i]
	if c == `[` {
		i++
		index := 0
		digits := 0
		for i < n && key.str[i] >= `0` && key.str[i] <= `9` {
			index = index * 10 + int(key.str[i] - `0`)
			digits++
			i++
		}
		if digits == 0 || i >= n || key.str[i] != `]` {
			return none
		}
		*pos = i + 1
		return KeyPart{
			kind:  .index
			index: index
		}
	}
	start := i
	end := i
	if c == `"` || c == `'` {
		start++
		i++
		for i < n && key.str[i] != c {
			i++
		}
		if i >= n {
			return none
		}
		end = i
		i++
	} else {
		for i < n && key.str[i] != `.` && key.str[i] != `[` {
			i++
		}
		end = i
	}
	*pos = i
	return KeyPart{
		kind: .name
		name: string{
			str: key.str + start
			len: u32(end - start)
		}
	}
}

// find_from returns a view of the value in `value` found by `key` from byte `pos` on, or `none`.
fn find_from(value Any, key string, pos int) ?Any {
	current := value
	i := pos
	for {
		part := next_key_part(key, &i)?
		match part.kind {
			.end {
				return current
			}
			.index {
				if current.kind != .array || part.index >= current.array_value.len {
					return none
				}
				current = current.array_value[part.index]
			}
			.name {
				if current.kind != .map || part.name !in current.map_value {
					return none
				}
				current = current.map_value[part.name]
			}
		}
	}
	return none
}

// reflect returns `defaults` with fields set to 1st level keys of the same name, allocated by `al`.
// A field can be mapped to another key with `@[toml: 'key']` and skipped with `@[skip]`.
pub fn (a &Any) reflect(defaults $T, al mem.Allocator) T {
	reflected := defaults
	push_context {
		context.@allocator = __pick_allocator(al, context.@allocator)
		decode_struct(*a, &reflected)
	}
	return reflected
}
