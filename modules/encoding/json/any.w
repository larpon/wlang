// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strconv

pub enum AnyKind {
	null
	bool
	number
	string
	array
	map
}

// Any is any JSON value.
pub struct Any {
	kind       AnyKind
	bool_value bool
	key        string // key of a member of a `.map`
	text_value string // text of `.string` and `.number` values
	items      []Any // elements of `.array`, members of `.map`
}

// clone returns a copy of `a` and all values in it allocated by `al`. Free with `Any.free`.
pub fn (a &Any) clone(al mem.Allocator) Any {
	alloc := __pick_allocator(al, context.@allocator)
	copy := *a
	if a.key.len > 0 {
		copy.key = a.key.clone(alloc)
	}
	if a.text_value.len > 0 {
		copy.text_value = a.text_value.clone(alloc)
	}
	copy.items = []Any{cap: a.items.len, @allocator: alloc}
	for item in a.items {
		copy.items << item.clone(alloc)
	}
	return copy
}

// free frees `a` and all values in it, allocated by `al` with `Any.clone`, `to_any` or `decode`.
// NOTE: values of a `Doc` are freed with `Doc.free`.
pub fn (a &Any) free(al mem.Allocator) {
	alloc := __pick_allocator(al, context.@allocator)
	for i in 0..a.items.len {
		a.items[i].free(alloc)
	}
	a.items.free()
	if a.key.len > 0 {
		alloc.free(a.key.str)
	}
	if a.text_value.len > 0 {
		alloc.free(a.text_value.str)
	}
	*a = null
}

fn (a &Any) free_items() {
	for i in 0..a.items.len {
		a.items[i].free_items()
	}
	a.items.free()
}

// string returns `a` as a new string allocated by `al`.
// Arrays and maps are returned as JSON text.
pub fn (a &Any) string(al mem.Allocator) string {
	match a.kind {
		.string, .number { return a.text_value.clone(al) }
		.null { return 'null'.clone(al) }
		.bool { return a.bool_value.str(al) }
		.array, .map { return a.to_json(al) }
	}
	return ''
}

// to_json returns `a` as JSON text allocated by `al`.
pub fn (a &Any) to_json(al mem.Allocator) string {
	return encode(*a, al)
}

// text returns a view of the text of a string or number `a`, or `''` for other kinds.
pub fn (a &Any) text() string {
	if a.is_number_or_string() {
		return a.text_value
	}
	return ''
}

@[inline]
fn (a &Any) is_number_or_string() bool {
	return a.kind == .number || a.kind == .string
}

// i64 returns `a` as a 64-bit integer, or `0` if it is not a number.
// Numbers with a fraction are truncated and strings are parsed.
pub fn (a &Any) i64() i64 {
	if a.kind == .bool {
		return if a.bool_value { i64(1) } else { i64(0) }
	}
	if !a.is_number_or_string() {
		return 0
	}
	return strconv.common_parse_int(a.text_value, 10, 64, true, true) or { i64(a.f64()) }
}

// int returns `a` as a 32-bit integer like `i64`.
pub fn (a &Any) int() int {
	return int(a.i64())
}

// u64 returns `a` as a 64-bit unsigned integer like `i64`.
pub fn (a &Any) u64() u64 {
	if a.kind == .bool {
		return if a.bool_value { u64(1) } else { u64(0) }
	}
	if !a.is_number_or_string() {
		return 0
	}
	return strconv.common_parse_uint(a.text_value, 10, 64, true, true) or { u64(a.f64()) }
}

// f64 returns `a` as a 64-bit float, or `0.0` if it is not a number.
pub fn (a &Any) f64() f64 {
	if !a.is_number_or_string() {
		return 0.0
	}
	return strconv.atof64(a.text_value) or { 0.0 }
}

// f32 returns `a` as a 32-bit float like `f64`.
pub fn (a &Any) f32() f32 {
	return f32(a.f64())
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
		return a.items
	}
	return []Any{}
}

// members returns a view of the members of map `a`, or an empty array for other kinds.
pub fn (a &Any) members() []Any {
	if a.kind == .map {
		return a.items
	}
	return []Any{}
}

// as_map returns a map allocated by `al` with views of the members of map `a`, or an empty map for other kinds.
pub fn (a &Any) as_map(al mem.Allocator) #[string]Any {
	if a.kind != .map {
		return #[string]Any{}
	}
	mp := #[string]Any{@allocator: __pick_allocator(al, context.@allocator)}
	for item in a.items {
		mp[item.key] = item
	}
	return mp
}

// get returns a view of the value of `key` in the map `a`, or `none`.
pub fn (a &Any) get(key string) ?Any {
	if a.kind == .map {
		for i := a.items.len - 1; i >= 0; i-- {
			if a.items[i].key == key {
				return a.items[i]
			}
		}
	}
	return none
}

// default_to returns `value` if `a` is `null`, otherwise `a`.
// It can be used to set default values for missing keys: `doc.value('wrong.key').default_to(value).int()`.
pub fn (a &Any) default_to(value Any) Any {
	if a.kind == .null {
		return value
	}
	return *a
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
	value := find_from(*a, key, 0) or { return error('json: no value for key `${key}`'@error) }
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
				if current.kind != .array || part.index >= current.items.len {
					return none
				}
				current = current.items[part.index]
			}
			.name {
				current = current.get(part.name)?
			}
		}
	}
	return none
}

// reflect returns `defaults` with fields set to keys of the same name, allocated by `al`.
// A field can be mapped to another key with `@[json: 'key']` and skipped with `@[skip]`.
pub fn (a &Any) reflect(defaults $T, al mem.Allocator) T {
	return a.decode(defaults, al) or { defaults }
}

// decode returns `a` decoded into `defaults`, fields are allocated by `al`.
// Fields without a value in `a` keep their value in `defaults`.
pub fn (a &Any) decode(defaults $T, al mem.Allocator) !T {
	result := defaults
	text := encode(*a, context.@allocator)
	defer {
		context.@allocator.free(text.str)
	}
	push_context {
		context.@allocator = __pick_allocator(al, context.@allocator)
		decode_text(text, &result)!
	}
	return result
}

// value returns a view of the value of `key` in the array, or `null`.
// See `Any.value` for the query syntax.
pub fn (a []Any) value(key string) Any {
	arr := Any{
		kind:  .array
		items: a
	}
	return find_from(arr, key, 0) or { null }
}

// as_strings returns the elements of the array as strings, the array and strings are allocated by `al`.
pub fn (a []Any) as_strings(al mem.Allocator) []string {
	alloc := __pick_allocator(al, context.@allocator)
	result := []string{cap: a.len, @allocator: alloc}
	for item in a {
		result << item.string(alloc)
	}
	return result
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
