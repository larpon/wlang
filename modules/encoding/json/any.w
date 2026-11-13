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

// Any is a struct for representing any JSON value
pub struct Any {
	kind       AnyKind
	bool_value bool
	key        string // used for values of a map
	text       string // value of `.string` and `.number`
	items      []Any //  values of `.array` and `.map`
}

// free frees the memory of `a` and all values in it.
// The values must be allocated by `al` with `decode` or `to_any`.
// NOTE: the values of a `Doc` are freed with `Doc.free`
pub fn (a &Any) free(al mem.Allocator) {
	for i in 0..a.items.len {
		a.items[i].free(al)
	}
	a.items.free()
	if a.key.len > 0 {
		al.free(a.key.str)
	}
	if a.text.len > 0 {
		al.free(a.text.str)
	}
}

// free_items frees the `items` of `a` and of all values in them.
fn (a &Any) free_items() {
	for i in 0..a.items.len {
		a.items[i].free_items()
	}
	a.items.free()
}

// string returns `a` as a string. Arrays and maps are returned as JSON text.
pub fn (a &Any) string(al mem.Allocator) string {
	match a.kind {
		.string, .number { return a.text.clone(al) }
		.null { return 'null'.clone(al) }
		.bool { return a.bool_value.str(al) }
		.array, .map { return a.to_json(al) }
	}
	return ''
}

// to_json returns `a` as JSON text.
pub fn (a &Any) to_json(al mem.Allocator) string {
	return encode(*a, al)
}

// is_number_or_string returns `true` if `a` has a number in its text.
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
	return strconv.common_parse_int(a.text, 10, 64, true, true) or { i64(a.f64()) }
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
	return strconv.common_parse_uint(a.text, 10, 64, true, true) or { u64(a.f64()) }
}

// f64 returns `a` as a 64-bit float, or `0.0` if it is not a number.
pub fn (a &Any) f64() f64 {
	if !a.is_number_or_string() {
		return 0.0
	}
	return strconv.atof64(a.text) or { 0.0 }
}

// f32 returns `a` as a 32-bit float like `f64`.
pub fn (a &Any) f32() f32 {
	return f32(a.f64())
}

// bool returns `a` as a boolean.
pub fn (a &Any) bool() bool {
	match a.kind {
		.bool { return a.bool_value }
		.string { return a.text.bool() }
		else { return false }
	}
}

// array returns `a` as an array.
pub fn (a &Any) array() []Any {
	if a.kind == .array || a.kind == .map {
		return a.items
	}
	arr := []Any{}
	if a.kind != .null {
		arr << *a
	}
	return arr
}

// as_map returns `a` as a map (JSON object).
pub fn (a &Any) as_map() #[string]Any {
	mp := #[string]Any{}
	if a.kind == .map {
		for item in a.items {
			mp[item.key] = item
		}
	} else if a.kind == .array {
		for i, item in a.items {
			mp['${i}'] = item
		}
	} else if a.kind != .null {
		mp['0'] = *a
	}
	return mp
}

// get returns the value of `key` in the map `a`, or `none`.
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
// It can be used to set default values for missing keys: `doc.value('wrong.key').default_to(any).int()`.
pub fn (a &Any) default_to(value Any) Any {
	if a.kind == .null {
		return value
	}
	return *a
}

// value returns the value of `key` in `a`, or `null`.
//
// `key` supports a small query syntax:
// maps can be queried in "dotted" form e.g. `a.b.c`,
// quoted keys are supported as `a."b.c"` or `a.'b.c'` and
// arrays can be queried with `a[0].b[1].[2]`.
pub fn (a &Any) value(key string) Any {
	return a.find(key) or { null }
}

// value_opt returns the value of `key` in `a`, see `value`,
// or an error if the key is not valid or there is no value for the key.
pub fn (a &Any) value_opt(key string) !Any {
	value := a.find(key) or { return error('json: no value for key `${key}`'@error) }
	return value
}

// find returns the value of `key` in `a`, or `none`.
fn (a &Any) find(key string) ?Any {
	current := *a
	n := int(key.len)
	i := 0
	for i < n {
		c := key.str[i]
		if c == `.` {
			i++
			continue
		}
		if c == `[` {
			i++
			index := 0
			digits := 0
			for i < n && key.str[i] >= `0` && key.str[i] <= `9` {
				index = index * 10 + int(key.str[i] - `0`)
				digits++
				i++
			}
			if digits == 0 || i >= n || key.str[i] != `]` || current.kind != .array || index >= current.items.len {
				return none
			}
			i++
			current = current.items[index]
			continue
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
		part := string{
			str: key.str + start
			len: u32(end - start)
		}
		current = current.get(part) or { return none }
	}
	return current
}

// reflect returns `defaults` with the fields set to the values of the keys of the same name.
// A field can be mapped to another key with `@[json: 'key']` and skipped with `@[skip]`.
pub fn (a &Any) reflect(defaults $T) T {
	return a.decode(defaults) or { defaults }
}

// decode returns `a` decoded into `defaults`.
// Values missing in `a` keep their value in `defaults`.
pub fn (a &Any) decode(defaults $T) !T {
	result := defaults
	text := encode(*a, context.@allocator)
	defer {
		context.@allocator.free(text.str)
	}
	decode_text(text, &result)!
	return result
}

// value returns the value of `key` in the array, or `null`.
// See `Any.value` for the query syntax.
pub fn (a []Any) value(key string) Any {
	arr := Any{
		kind:  .array
		items: a
	}
	return arr.value(key)
}

// as_strings returns the elements of the array as strings.
pub fn (a []Any) as_strings(al mem.Allocator) []string {
	result := []string{cap: a.len, @allocator: al}
	for item in a {
		result << item.string(al)
	}
	return result
}

// value returns the value of `key` in the map, or `null`.
// See `Any.value` for the query syntax.
pub fn (m #[string]Any) value(key string) Any {
	items := []Any{cap: m.len, @allocator: context.temp_allocator}
	for k, v in m {
		item := v
		item.key = k
		items << item
	}
	a := Any{
		kind:  .map
		items: items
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
