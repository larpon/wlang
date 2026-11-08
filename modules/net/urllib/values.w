// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

struct QueryValue {
	key   string
	value string
}

pub struct Values {
	data      []QueryValue
	len       int // number of key value pairs
	allocator mem.Allocator
}

// make_values returns an empty `Values` that allocates via `a`.
pub fn make_values(a mem.Allocator) Values {
	alloc :: __pick_allocator(a, context.@allocator)
	return Values{
		data:      []QueryValue{@allocator: alloc}
		allocator: alloc
	}
}

// free frees all keys and values of `v`.
pub fn (v &Values) free() {
	for qv in v.data {
		free_str(qv.key, v.allocator)
		free_str(qv.value, v.allocator)
	}
	v.data.free()
	v.len = 0
}

// get returns the first value of `key`, borrowing the memory of `v`, or `none`.
pub fn (v &Values) get(key string) ?string {
	for qv in v.data {
		if qv.key == key {
			return qv.value
		}
	}
	return none
}

// get_all returns all values of `key` in a new array, the strings borrow the memory of `v`.
pub fn (v &Values) get_all(key string, a mem.Allocator) []string {
	alloc :: __pick_allocator(a, context.@allocator)
	out := []string{@allocator: alloc}
	for qv in v.data {
		if qv.key == key {
			out << qv.value
		}
	}
	return out
}

// set sets all values of `key` to `value`, or adds `key` if it is not there.
pub fn (v &Values) set(key string, value string) {
	found := false
	for i in 0..v.data.len {
		if v.data[i].key == key {
			found = true
			free_str(v.data[i].value, v.allocator)
			qv := v.data[i]
			qv.value = value.clone(v.allocator)
			v.data[i] = qv
		}
	}
	if !found {
		v.add(key, value)
	}
}

// add adds `value` to `key`, after the values `key` already has.
pub fn (v &Values) add(key string, value string) {
	v.add_owned(key.clone(v.allocator), value.clone(v.allocator))
}

fn (v &Values) add_owned(key string, value string) {
	v.data << QueryValue{
		key:   key
		value: value
	}
	v.len = v.data.len
}

// del deletes all values of `key`.
pub fn (v &Values) del(key string) {
	i := 0
	for i < v.data.len {
		if v.data[i].key == key {
			free_str(v.data[i].key, v.allocator)
			free_str(v.data[i].value, v.allocator)
			v.data.delete(i)
		} else {
			i++
		}
	}
	v.len = v.data.len
}

// values returns all non empty values in a new array, the strings borrow the memory of `v`.
pub fn (v &Values) values(a mem.Allocator) []string {
	alloc :: __pick_allocator(a, context.@allocator)
	out := []string{@allocator: alloc}
	for qv in v.data {
		if qv.value.len > 0 {
			out << qv.value
		}
	}
	return out
}

// to_map returns a new map of all keys to their values, the strings borrow the memory of `v`.
// NOTE: the caller frees the arrays in the map and the map, via `a`.
pub fn (v &Values) to_map(a mem.Allocator) #[string][]string {
	alloc :: __pick_allocator(a, context.@allocator)
	out := #[string][]string{@allocator: alloc}
	for qv in v.data {
		values := out[qv.key] or { []string{@allocator: alloc} }
		values << qv.value
		out[qv.key] = values
	}
	return out
}

// encode returns `v` in URL encoded form, like `bar=baz&foo=quux`, allocated via `a`.
pub fn (v &Values) encode(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf := strings.new_builder(64, alloc)
	for qv in v.data {
		if buf.len > 0 {
			buf.write_u8(u8(`&`))
		}
		write_escaped(buf, qv.key, .encode_query_component)
		if qv.value.len == 0 {
			continue
		}
		buf.write_u8(u8(`=`))
		write_escaped(buf, qv.value, .encode_query_component)
	}
	out := buf.clone(alloc)
	buf.free()
	return out
}

// parse_query parses the URL encoded query `query` of `key=value` pairs separated by `&` or `;`.
// A pair without `=` is a key with an empty value. It returns an error if an escape is malformed.
pub fn parse_query(query string, a mem.Allocator) !Values {
	values := make_values(a)
	if !values.add_query(query) {
		values.free()
		return error('net.urllib.parse_query: failed parsing query string')
	}
	return values
}

// add_query adds the pairs of `query` to `v`, skipping malformed ones, and returns `false` if it skipped one.
fn (v &Values) add_query(query string) bool {
	is_ok := true
	q := query
	for q.len > 0 {
		key := q
		amp :: q.index_any('&;')
		if amp >= 0 {
			key = view(q, 0, amp)
			q = view(q, amp + 1, int(q.len))
		} else {
			q = string{}
		}
		if key.len == 0 {
			continue
		}
		value := string{}
		eq :: key.index_u8(u8(`=`))
		if eq >= 0 {
			value = view(key, eq + 1, int(key.len))
			key = view(key, 0, eq)
		}
		key_text := unescape(key, .encode_query_component, v.allocator) or {
			is_ok = false
			continue
		}
		value_text := unescape(value, .encode_query_component, v.allocator) or {
			free_str(key_text, v.allocator)
			is_ok = false
			continue
		}
		v.add_owned(key_text, value_text)
	}
	return is_ok
}
