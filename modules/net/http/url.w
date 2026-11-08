// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

fn hex_val(c u8) int {
	if c >= u8(`0`) && c <= u8(`9`) {
		return int(c - u8(`0`))
	}
	if c >= u8(`a`) && c <= u8(`f`) {
		return int(c - u8(`a`)) + 10
	}
	if c >= u8(`A`) && c <= u8(`F`) {
		return int(c - u8(`A`)) + 10
	}
	return -1
}

// split_target splits request target `target` into `path` and `query`, `?` excluded.
pub fn split_target(buf &u8, target Slice, path &Slice, query &Slice) {
	end := target.off + target.len
	for i in target.off..end {
		if buf[i] == u8(`#`) {
			end = i
			break
		}
	}
	query_start := -1
	for i in target.off..end {
		if buf[i] == u8(`?`) {
			query_start = i
			break
		}
	}
	if query_start < 0 {
		path.off = target.off
		path.len = end - target.off
		query.off = end
		query.len = 0
		return
	}
	path.off = target.off
	path.len = query_start - target.off
	query.off = query_start + 1
	query.len = end - (query_start + 1)
}

c_device_names :: [
	// Windows device names, unsafe as a file name
	'CON',
	'PRN',
	'AUX',
	'NUL',
	'COM1',
	'COM2',
	'COM3',
	'COM4',
	'COM5',
	'COM6',
	'COM7',
	'COM8',
	'COM9',
	'LPT1',
	'LPT2',
	'LPT3',
	'LPT4',
	'LPT5',
	'LPT6',
	'LPT7',
	'LPT8',
	'LPT9',
]

// is_unsafe_segment returns `true` if the `n` bytes at `p` form a path segment that a file system may map differently.
fn is_unsafe_segment(p &u8, n int) bool {
	if n == 0 {
		return false
	}
	last :: p[n - 1]
	if last == u8(`.`) || last == u8(` `) {
		return true // `.`, `..` and all other dot only segments
	}
	base_len := 0
	for base_len < n && p[base_len] != u8(`.`) {
		base_len++
	}
	for base_len > 0 && p[base_len - 1] == u8(` `) {
		base_len--
	}
	base :: Slice{off: 0, len: base_len}
	for name in c_device_names {
		if slice_eq_ci(p, base, name) {
			return true
		}
	}
	return false
}

// decode_path percent decodes path `s` of `buf` into `dst` and returns the decoded length, or `-1`.
// Unsafe are `%2f`, NUL, `\`, `:` and `is_unsafe_segment` == `true.
pub fn decode_path(buf &u8, s Slice, dst &u8, dst_cap int) int {
	if s.len == 0 || buf[s.off] != u8(`/`) {
		return -1
	}
	n := 0
	seg_start := 0
	i := 0
	for i < s.len {
		c := buf[s.off + i]
		if c == u8(`%`) {
			if i + 2 >= s.len {
				return -1
			}
			hi :: hex_val(buf[s.off + i + 1])
			lo :: hex_val(buf[s.off + i + 2])
			if hi < 0 || lo < 0 {
				return -1
			}
			c = u8(hi * 16 + lo)
			if c == u8(`/`) {
				return -1
			}
			i = i + 3
		} else {
			i++
		}
		if c == u8(0) || c == u8(`\\`) || c == u8(`:`) {
			return -1
		}
		if n >= dst_cap {
			return -1
		}
		if c == u8(`/`) {
			if is_unsafe_segment(dst + seg_start, n - seg_start) {
				return -1
			}
			dst[n] = c
			n++
			seg_start = n
			continue
		}
		dst[n] = c
		n++
	}
	if is_unsafe_segment(dst + seg_start, n - seg_start) {
		return -1
	}
	return n
}

// query_value sets `out` to encoded value of parameter `name` in query `q` of `buf`.
pub fn query_value(buf &u8, q Slice, name string, out &Slice) bool {
	name_len :: int(name.len)
	if q.len == 0 || name_len == 0 {
		return false
	}
	end :: q.off + q.len
	i := q.off
	for i < end {
		key_start := i
		key_end := -1
		j := i
		for j < end {
			c :: buf[j]
			if c == u8(`=`) && key_end < 0 {
				key_end = j
			}
			if c == u8(`&`) {
				break
			}
			j++
		}
		val_start := if key_end < 0 { j } else { key_end + 1 }
		if key_end < 0 {
			key_end = j
		}
		if key_end - key_start == name_len {
			hit := true
			for k in 0..name_len {
				if buf[key_start + k] != name.at(k) {
					hit = false
					break
				}
			}
			if hit {
				out.off = val_start
				out.len = j - val_start
				return true
			}
		}
		i = j + 1
	}
	return false
}

// decode_component percent decodes `s` of `buf`, `+` as a space, into `dst` and returns the decoded length, or `-1`.
pub fn decode_component(buf &u8, s Slice, dst &u8, dst_cap int) int {
	n := 0
	i := 0
	for i < s.len {
		if n >= dst_cap {
			return -1
		}
		c := buf[s.off + i]
		if c == u8(`%`) {
			if i + 2 >= s.len {
				return -1
			}
			hi :: hex_val(buf[s.off + i + 1])
			lo :: hex_val(buf[s.off + i + 2])
			if hi < 0 || lo < 0 {
				return -1
			}
			c = u8(hi * 16 + lo)
			i = i + 3
		} else {
			if c == u8(`+`) {
				c = u8(` `)
			}
			i++
		}
		dst[n] = c
		n++
	}
	return n
}

// is_unreserved returns `true` for RFC 3986 URI bytes.
fn is_unreserved(c u8) bool {
	if c >= u8(`a`) && c <= u8(`z`) {
		return true
	}
	if c >= u8(`A`) && c <= u8(`Z`) {
		return true
	}
	if c >= u8(`0`) && c <= u8(`9`) {
		return true
	}
	return c == u8(`-`) || c == u8(`_`) || c == u8(`.`) || c == u8(`~`)
}

// encode_component percent encodes the first `n` bytes at `p` into `b`.
pub fn encode_component(b strings.Builder, p &u8, n int) {
	digits :: '0123456789ABCDEF'
	for i in 0..n {
		c :: p[i]
		if is_unreserved(c) {
			b.write_u8(c)
			continue
		}
		b.write_u8(u8(`%`))
		b.write_u8(digits.at(int(c >> u8(4))))
		b.write_u8(digits.at(int(c & u8(15))))
	}
}

// ext_of returns the file name extension of the first `n` bytes at `p`, dot excluded, or an empty slice.
pub fn ext_of(p &u8, n int) Slice {
	dot := -1
	i := n - 1
	for i >= 0 {
		c :: p[i]
		if c == u8(`/`) {
			break
		}
		if c == u8(`.`) {
			dot = i
			break
		}
		i--
	}
	if dot < 0 || dot == n - 1 {
		return Slice{off: n, len: 0}
	}
	return Slice{off: dot + 1, len: n - dot - 1}
}

// join_path joins `base` and the `n` bytes of `decode_path` result `path` into `dst` (NUL terminated) and returns the  length, or `-1`.
pub fn join_path(dst &u8, dst_cap int, base string, path &u8, n int) int {
	base_len := int(base.len)
	for base_len > 0 && base.at(base_len - 1) == u8(`/`) {
		base_len--
	}
	total :: base_len + n
	if total + 1 > dst_cap {
		return -1
	}
	if base_len > 0 {
		mem.memcpy(dst, base.str, isize(base_len))
	}
	if n > 0 {
		mem.memcpy(dst + base_len, path, isize(n))
	}
	dst[total] = 0
	return total
}

// next_param sets `name` and `value` to next `name=value` pair of a query or form `q` of `buf` at or after `pos`.
// next_param returns `false` if no pairs are left. A pair without `=` has an empty value.
pub fn next_param(buf &u8, q Slice, pos &int, name &Slice, value &Slice) bool {
	end :: q.off + q.len
	if *pos < q.off {
		*pos = q.off
	}
	for *pos < end {
		start :: *pos
		i := start
		for i < end && buf[i] != u8(`&`) {
			i++
		}
		*pos = i + 1
		if i == start {
			continue
		}
		eq := start
		for eq < i && buf[eq] != u8(`=`) {
			eq++
		}
		*name = Slice{off: start, len: eq - start}
		*value = if eq < i { Slice{off: eq + 1, len: i - eq - 1} } else { Slice{off: i, len: 0} }
		return true
	}
	return false
}

// parse_form returns decoded fields of URL encoded form `text`, allocated via `a`.
// NOTE: fields that repeat keep last known value and fields that does not decode is ignored.
pub fn parse_form(text string, a mem.Allocator) #[string]string {
	alloc :: __pick_allocator(a, context.@allocator)
	form := #[string]string{@allocator: alloc}
	q :: Slice{off: 0, len: int(text.len)}
	pos := 0
	name := Slice{}
	value := Slice{}
	for next_param(text.str, q, &pos, &name, &value) {
		key :: decode_form_part(text.str, name, alloc) or { continue }
		val :: decode_form_part(text.str, value, alloc) or {
			alloc.free(key.str)
			continue
		}
		if old := form[key] {
			form[key] = val
			// the map keeps its own key
			alloc.free(old.str)
			alloc.free(key.str)
			continue
		}
		form[key] = val
	}
	return form
}

fn decode_form_part(buf &u8, s Slice, a mem.Allocator) ?string {
	p := &u8(a.alloc(u64(s.len + 1)))
	n :: decode_component(buf, s, p, s.len)
	if n < 0 {
		a.free(p)
		return none
	}
	p[n] = 0
	return raw_str(p, n)
}

// url_encode_form_data returns `data` as a URL encoded form, allocated via `a`.
pub fn url_encode_form_data(data #[string]string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	b := strings.new_builder(64, alloc)
	for key, value in data {
		if b.len > 0 {
			b.write_u8(u8(`&`))
		}
		encode_component(b, key.str, int(key.len))
		b.write_u8(u8(`=`))
		encode_component(b, value.str, int(value.len))
	}
	out :: b.clone(alloc)
	b.free()
	return out
}
