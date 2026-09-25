// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strconv

// string is the internal W string implementation.
// Strings in W are immutable and have no grow/free path, thus no allocator needed.
pub struct string {
	str &u8
	len u32
}

pub fn (s string) substr(start int, end int, a mem.Allocator) string {
	s_len := int(s.len)
	if start < 0 || start > s_len {
		// TODO: hide behind no-bounds-check
		panic('string.substr: start index out of range')
	}
	if end < start || end > s_len {
		// TODO: hide behind no-bounds-check
		panic('string.substr: end index out of range')
	}
	slen := end - start
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(slen + 1))
	mem.memcpy(new_str, s.str + start, slen)
	new_str[slen] = 0
	return string{str: new_str, len: slen}
}

// is_empty returns `true` if `s` has no characters.
pub fn (s string) is_empty() bool {
	return s.len == 0
}

// cstring_to_wstring copies a NULL terminated C string `p` into a W `string`.
pub fn cstring_to_wstring(p &u8, a mem.Allocator) string {
	n := int(mem.strlen(p))
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(n + 1))
	mem.memcpy(new_str, p, isize(n))
	new_str[n] = 0
	return string{str: new_str, len: n}
}

// at returns the byte at index `i`.
pub fn (s string) at(i int) u8 {
	if i < 0 || i >= int(s.len) {
		panic('string.at: index out of range')
	}
	return s.str[i]
}

// bytes returns a byte array, (`[]u8`) copy of the `string` bytes (no NULL terminator).
pub fn (s string) bytes(a mem.Allocator) []u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	n := int(s.len)
	res := []u8{len: n, @allocator: alloc}
	if n > 0 {
		mem.memcpy(res.data, s.str, isize(n))
	}
	return res
}

// repeat returns a new string with `count` number of copies of the string it was called on.
pub fn (s string) repeat(count int, a mem.Allocator) string {
	if count <= 0 {
		return ''
	} else if count == 1 {
		return s.clone(a)
	}
	alloc :: __pick_allocator(a, context.@allocator)
	n := int(s.len)
	new_len := n * count
	new_str := alloc.alloc(u64(new_len + 1))
	for i in 0..count {
		mem.memcpy(new_str + i * n, s.str, n)
	}
	new_str[new_len] = 0
	return string{str: new_str, len: new_len}
}

// int returns the value of the string as an integer.
// Example: `'1'.int() == 1`
// NOTE: Base is implied by the prefix (`0x`, `0o`, `0b`, leading `0`)
pub fn (s string) int() int {
	return int(strconv.common_parse_int(s, 0, 32, false, false) or { 0 })
}

// i64 returns the value of the string as an `i64`.
pub fn (s string) i64() i64 {
	return strconv.common_parse_int(s, 0, 64, false, false) or { 0 }
}

// i32 returns the value of the string as an `i32`.
pub fn (s string) i32() i32 {
	return i32(strconv.common_parse_int(s, 0, 32, false, false) or { 0 })
}

// i16 returns the value of the string as an `i16`.
pub fn (s string) i16() i16 {
	return i16(strconv.common_parse_int(s, 0, 16, false, false) or { 0 })
}

// i8 returns the value of the string as an `i8`.
pub fn (s string) i8() i8 {
	return i8(strconv.common_parse_int(s, 0, 8, false, false) or { 0 })
}

// u64 returns the value of the string as an `u64`.
pub fn (s string) u64() u64 {
	return strconv.common_parse_uint(s, 0, 64, false, false) or { 0 }
}

// u32 returns the value of the string as an `u32`.
pub fn (s string) u32() u32 {
	return u32(strconv.common_parse_uint(s, 0, 32, false, false) or { 0 })
}

// u16 returns the value of the string as an `u16`.
pub fn (s string) u16() u16 {
	return u16(strconv.common_parse_uint(s, 0, 16, false, false) or { 0 })
}

// u8 returns the value of the string as an `u8`.
pub fn (s string) u8() u8 {
	return u8(strconv.common_parse_uint(s, 0, 8, false, false) or { 0 })
}

// f64 returns the value of the string as an `f64`.
pub fn (s string) f64() f64 {
	return strconv.atof64(s) or { 0.0 }
}

// f32 returns the value of the string as an `f32`.
pub fn (s string) f32() f32 {
	return f32(s.f64())
}

// index_u8 returns the index of the first `c` in `s`, or `-1` if absent.
pub fn (s string) index_u8(c u8) int {
	if s.len == 0 {
		return -1
	}
	p :: mem.memchr(s.str, int(c), isize(s.len))
	if p == nil {
		return -1
	}
	return int(u64(p) - u64(s.str))
}

// contains_u8 returns `true` if `s` holds the byte `c`.
pub fn (s string) contains_u8(c u8) bool {
	return s.index_u8(c) >= 0
}

// __index returns the position of the first character of the input string.
// It will return `-1` if the input string can't be found.
fn (s string) __index(p string) int {
	if p.len > s.len || p.len == 0 {
		return -1
	}
	pn :: int(p.len)
	for i := 0; i <= int(s.len) - pn; i++ {
		if mem.memcmp(s.str + i, p.str, isize(pn)) == 0 {
			return i
		}
	}
	return -1
}

// __index_last returns the position of the first character of the last occurrence of `p` in `s`.
// It will return `-1` if `p` can't be found.
fn (s string) __index_last(p string) int {
	if p.len > s.len || p.len == 0 {
		return -1
	}
	pn :: int(p.len)
	for i := int(s.len) - pn; i >= 0; i-- {
		if mem.memcmp(s.str + i, p.str, isize(pn)) == 0 {
			return i
		}
	}
	return -1
}

// index returns the position of the first character of the first occurrence of the `needle` string in `s`.
// It will return `none` if the `needle` string can't be found in `s`.
pub fn (s string) index(needle string) ?int {
	idx :: s.__index(needle)
	if idx == -1 {
		return none
	}
	return idx
}

// last_index returns the position of the first character of the *last* occurrence of the `needle` string in `s`.
// It will return `none` if the `needle` string can't be found in `s`.
pub fn (s string) last_index(needle string) ?int {
	idx :: s.__index_last(needle)
	if idx == -1 {
		return none
	}
	return idx
}

// contains returns `true` if the string contains `substr`.
// See also: `string.index`
pub fn (s string) contains(substr string) bool {
	if substr.len == 0 {
		return true
	}
	if substr.len == 1 {
		return s.contains_u8(substr.str[0])
	}
	return s.__index(substr) != -1
}

// all_before returns the contents before `sub` in the string.
// If the substring is not found, it returns the full input string.
// Example: assert '23:34:45.234'.all_before('.') == '23:34:45'
// Example: assert 'abcd'.all_before('.') == 'abcd'
pub fn (s string) all_before(sub string, a mem.Allocator) string {
	pos :: s.__index(sub)
	if pos == -1 {
		return s.clone(a)
	}
	return s.substr(0, pos, a)
}

// all_before_last returns the contents before the last occurrence of `sub` in the string.
// If the substring is not found, it returns the full input string.
// Example: assert '23:34:45.234'.all_before_last(':') == '23:34'
// Example: assert 'abcd'.all_before_last('.') == 'abcd'
pub fn (s string) all_before_last(sub string, a mem.Allocator) string {
	pos :: s.__index_last(sub)
	if pos == -1 {
		return s.clone(a)
	}
	return s.substr(0, pos, a)
}

// all_after returns the contents after `sub` in the string.
// If the substring is not found, it returns the full input string.
// Example: assert '23:34:45.234'.all_after('.') == '234'
// Example: assert 'abcd'.all_after('z') == 'abcd'
pub fn (s string) all_after(sub string, a mem.Allocator) string {
	pos :: s.__index(sub)
	if pos == -1 {
		return s.clone(a)
	}
	return s.substr(pos + int(sub.len), int(s.len), a)
}

// all_after_last returns the contents after the last occurrence of `sub` in the string.
// If the substring is not found, it returns the full input string.
// Example: assert '23:34:45.234'.all_after_last(':') == '45.234'
// Example: assert 'abcd'.all_after_last('z') == 'abcd'
pub fn (s string) all_after_last(sub string, a mem.Allocator) string {
	pos :: s.__index_last(sub)
	if pos == -1 {
		return s.clone(a)
	}
	return s.substr(pos + int(sub.len), int(s.len), a)
}

// starts_with returns `true` if `s` begins with `prefix`.
pub fn (s string) starts_with(prefix string) bool {
	if prefix.len > s.len {
		return false
	}
	return mem.memcmp(s.str, prefix.str, isize(prefix.len)) == 0
}

// ends_with returns `true` if `s` ends with `suffix`.
pub fn (s string) ends_with(suffix string) bool {
	if suffix.len > s.len {
		return false
	}
	offset := int(s.len) - int(suffix.len)
	return mem.memcmp(s.str + offset, suffix.str, isize(suffix.len)) == 0
}

pub enum TrimMode {
	trim_left
	trim_right
	trim_both
}

// is_pure_ascii returns `true` if `s` contain only ASCII characters.
pub fn (s string) is_pure_ascii() bool {
	for i := 0; i < int(s.len); i++ {
		if s.str[i] >= u8(0x80) {
			return false
		}
	}
	return true
}

// trim_chars trims the bytes of `cutset` off `mode` end(s).
fn (s string) trim_chars(cutset string, mode TrimMode, a mem.Allocator) string {
	cn :: int(cutset.len)
	pos_left := 0
	pos_right := int(s.len) - 1
	cs_match := true
	for pos_left <= int(s.len) && pos_right >= -1 && cs_match {
		cs_match = false
		if mode == TrimMode.trim_left || mode == TrimMode.trim_both {
			for i := 0; i < cn; i++ {
				if s.str[pos_left] == cutset.str[i] {
					pos_left = pos_left + 1
					cs_match = true
					break
				}
			}
		}
		if mode == TrimMode.trim_right || mode == TrimMode.trim_both {
			for i := 0; i < cn; i++ {
				if s.str[pos_right] == cutset.str[i] {
					pos_right = pos_right - 1
					cs_match = true
					break
				}
			}
		}
		if pos_left > pos_right {
			return s.substr(0, 0, a)
		}
	}
	return s.substr(pos_left, pos_right + 1, a)
}

// __cutset_has_rune returns `true` if `cutset` contains rune `c`.
fn __cutset_has_rune(cutset string, c u32) bool {
	off := 0
	n :: int(cutset.len)
	for off < n {
		clen :: cutset.str[off].utf8_char_len()
		if __utf8_decode(cutset.str, off, clen) == c {
			return true
		}
		off = off + clen
	}
	return false
}

// __rune_start returns the offset of the first byte of the rune ending at `end`, at or after `from`.
fn __rune_start(s string, from int, end int) int {
	st := end - 1
	for st > from && (s.str[st] & u8(0xC0)) == u8(0x80) {
		st = st - 1
	}
	return st
}

// trim_runes trims runes in `cutset` off `mode` end(s).
fn (s string) trim_runes(cutset string, mode TrimMode, a mem.Allocator) string {
	left := 0
	right := int(s.len)
	cs_match := true
	for left < right && cs_match {
		cs_match = false
		if mode == TrimMode.trim_left || mode == TrimMode.trim_both {
			clen :: s.str[left].utf8_char_len()
			if __cutset_has_rune(cutset, __utf8_decode(s.str, left, clen)) {
				left = left + clen
				cs_match = true
			}
		}
		if (mode == TrimMode.trim_right || mode == TrimMode.trim_both) && left < right {
			st :: __rune_start(s, left, right)
			if __cutset_has_rune(cutset, __utf8_decode(s.str, st, s.str[st].utf8_char_len())) {
				right = st
				cs_match = true
			}
		}
	}
	return s.substr(left, right, a)
}

// trim trims any of the characters given in `cutset` from the start and end of `s`.
// Example: `assert ' ffHello W ffff'.trim(' f', a) == 'Hello W'`
pub fn (s string) trim(cutset string, a mem.Allocator) string {
	if s.len == 0 || cutset.len == 0 {
		return s.clone(a)
	}
	if cutset.is_pure_ascii() {
		return s.trim_chars(cutset, TrimMode.trim_both, a)
	}
	return s.trim_runes(cutset, TrimMode.trim_both, a)
}

// trim_left trims any of the characters given in `cutset` from the left of `s`.
// Example: `assert 'd Hello W developer'.trim_left(' d', a) == 'Hello W developer'`
pub fn (s string) trim_left(cutset string, a mem.Allocator) string {
	if s.len == 0 || cutset.len == 0 {
		return s.clone(a)
	}
	if cutset.is_pure_ascii() {
		return s.trim_chars(cutset, TrimMode.trim_left, a)
	}
	return s.trim_runes(cutset, TrimMode.trim_left, a)
}

// trim_right trims any of the characters given in `cutset` from the right of `s`.
// Example: `assert ' Hello W d'.trim_right(' d', a) == ' Hello W'`
pub fn (s string) trim_right(cutset string, a mem.Allocator) string {
	if s.len == 0 || cutset.len == 0 {
		return s.clone(a)
	}
	if cutset.is_pure_ascii() {
		return s.trim_chars(cutset, TrimMode.trim_right, a)
	}
	return s.trim_runes(cutset, TrimMode.trim_right, a)
}

// count returns the number of (non overlapping) occurrences of `substr` in `s`.
pub fn (s string) count(substr string) int {
	if s.len == 0 || substr.len == 0 || substr.len > s.len {
		return 0
	}
	sn :: int(s.len)
	pn :: int(substr.len)
	n := 0
	i := 0
	for i <= sn - pn {
		if mem.memcmp(s.str + i, substr.str, isize(pn)) == 0 {
			n = n + 1
			i = i + pn
		} else {
			i = i + 1
		}
	}
	return n
}

// replace returns a copy of `s` where every occurrence of `rep` is replaced with `with`.
pub fn (s string) replace(rep string, with string, a mem.Allocator) string {
	if s.len == 0 || rep.len == 0 || rep.len > s.len || !s.contains(rep) {
		return s.clone(a)
	}
	alloc :: __pick_allocator(a, context.@allocator)
	occ :: s.count(rep)
	sn :: int(s.len)
	pn :: int(rep.len)
	wn :: int(with.len)
	new_len :: sn + occ * (wn - pn)
	buf := alloc.alloc(u64(new_len + 1))
	i := 0
	o := 0
	seg := 0
	for i <= sn - pn {
		if mem.memcmp(s.str + i, rep.str, isize(pn)) == 0 {
			if i > seg {
				mem.memcpy(buf + o, s.str + seg, isize(i - seg))
				o = o + (i - seg)
			}
			if wn > 0 {
				mem.memcpy(buf + o, with.str, isize(wn))
				o = o + wn
			}
			i = i + pn
			seg = i
		} else {
			i++
		}
	}
	if seg < sn {
		mem.memcpy(buf + o, s.str + seg, isize(sn - seg))
	}
	buf[new_len] = 0
	return string{str: buf, len: u32(new_len)}
}

// __eq_at returns `true` if the bytes of `p` are found in `s` at index `i`.
fn (s string) __eq_at(i int, p string) bool {
	pn :: int(p.len)
	if i < 0 || i + pn > int(s.len) {
		return false
	}
	return mem.memcmp(s.str + i, p.str, isize(pn)) == 0
}

// fields returns a string array of the string split by `\t` and ` `
// Example: assert '\t\tv = v'.fields() == ['v', '=', 'v']
// Example: assert '  sss   ssss'.fields() == ['sss', 'ssss']
// NOTE: both array *and* the strings in it is allocated via `a`
pub fn (s string) fields(a mem.Allocator) []string {
	alloc :: __pick_allocator(a, context.@allocator)
	res := []string{@allocator: alloc}
	word_start := 0
	word_len := 0
	is_in_word := false
	is_space := false
	for i := 0; i < int(s.len); i++ {
		c :: s.str[i]
		is_space = c == u8(32) || c == u8(9) || c == u8(10)
		if !is_space {
			word_len++
		}
		if !is_in_word && !is_space {
			word_start = i
			is_in_word = true
			continue
		}
		if is_space && is_in_word {
			res << s.substr(word_start, word_start + word_len, alloc)
			is_in_word = false
			word_len = 0
			word_start = 0
			continue
		}
	}
	if is_in_word && word_len > 0 {
		// last word
		res << s.substr(word_start, int(s.len), alloc)
	}
	return res
}

// split_into_lines splits the string by newline characters.
// newlines are stripped.
// `\r` (MacOS), `\n` (POSIX), and `\r\n` (WinOS) line endings are all supported (including mixed line endings).
// NOTE: algorithm is "greedy", consuming '\r\n' as a single line ending with higher priority than '\r' and '\n' as multiple endings
// NOTE: both array *and* the strings in it is allocated via `a`
pub fn (s string) split_into_lines(a mem.Allocator) []string {
	alloc :: __pick_allocator(a, context.@allocator)
	res := []string{@allocator: alloc}
	if s.len == 0 {
		return res
	}
	cr :: u8(13)
	lf :: u8(10)
	line_start := 0
	for i := 0; i < int(s.len); i++ {
		if line_start <= i {
			if s.str[i] == lf {
				res << if line_start == i { ''.clone(alloc) } else { s.substr(line_start, i, alloc) }
				line_start = i + 1
			} else if s.str[i] == cr {
				res << if line_start == i { ''.clone(alloc) } else { s.substr(line_start, i, alloc) }
				if (i + 1) < int(s.len) && s.str[i + 1] == lf {
					line_start = i + 2
				} else {
					line_start = i + 1
				}
			}
		}
	}
	if line_start < int(s.len) {
		res << s.substr(line_start, int(s.len), alloc)
	}
	return res
}

// split splits the string into an array of strings at the given delimiter.
// If `delim` is empty the string is split by it's characters.
// Example: assert 'DEF'.split('') == ['D','E','F']
// Example: assert 'A B C'.split(' ') == ['A','B','C']
// NOTE: both array *and* the stringa in it is allocated via `a`
pub fn (s string) split(delim string, a mem.Allocator) []string {
	return s.split_nth(delim, 0, a)
}

// split_nth splits the string based on the passed `delim` substring.
// It returns the first Nth parts. When N=0, return all the splits.
// The last returned element has the remainder of the string, even if the remainder contains more `delim` substrings.
pub fn (s string) split_nth(delim string, nth int, a mem.Allocator) []string {
	alloc :: __pick_allocator(a, context.@allocator)
	res := []string{@allocator: alloc}
	sn :: int(s.len)
	dn :: int(delim.len)
	match dn {
		0 {
			for i := 0; i < sn; i++ {
				if nth > 0 && res.len == nth - 1 {
					res << s.substr(i, sn, alloc)
					break
				}
				res << s.substr(i, i + 1, alloc)
			}
		}
		1 {
			delim_byte :: delim.str[0]
			start := 0
			for i := 0; i < sn; i++ {
				if s.str[i] == delim_byte {
					if nth > 0 && res.len == nth - 1 {
						break
					}
					res << s.substr(start, i, alloc)
					start = i + 1
				}
			}
			if nth < 1 || res.len < nth {
				res << s.substr(start, sn, alloc)
			}
		}
		else {
			start := 0
			// Add up to `nth` segments left of every occurrence of the delimiter.
			i := 0
			for i + dn <= sn {
				if s.__eq_at(i, delim) {
					if nth > 0 && res.len == nth - 1 {
						break
					}
					res << s.substr(start, i, alloc)
					i = i + dn
					start = i
				} else {
					i++
				}
			}
			// Then add the remaining part of the string as the last segment.
			if nth < 1 || res.len < nth {
				res << s.substr(start, sn, alloc)
			}
		}
	}
	return res
}

// trim_space returns a copy of `s` with all leading and trailing white space removed.
pub fn (s string) trim_space(a mem.Allocator) string {
	return s.trim(' \n\t\v\f\r', a)
}

// trim_space_right returns a copy of `s` with all trailing white space removed.
pub fn (s string) trim_space_right(a mem.Allocator) string {
	return s.trim_right(' \n\t\v\f\r', a)
}

// trim_string_left returns a copy of `s` with `prefix` removed from its start, if present.
pub fn (s string) trim_string_left(prefix string, a mem.Allocator) string {
	if prefix.len > 0 && s.starts_with(prefix) {
		return s.substr(int(prefix.len), int(s.len), a)
	}
	return s.clone(a)
}

// trim_string_right returns a copy of `s` with `suffix` removed from its end, if present.
pub fn (s string) trim_string_right(suffix string, a mem.Allocator) string {
	if suffix.len > 0 && s.ends_with(suffix) {
		return s.substr(0, int(s.len) - int(suffix.len), a)
	}
	return s.clone(a)
}

// is_int returns `true` if `s` is an integer value like `42` or `-123`.
pub fn (s string) is_int() bool {
	if s.len == 0 {
		return false
	}
	i := 0
	c :: s.str[0]
	if c == `-` || c == `+` {
		if int(s.len) == 1 {
			return false
		}
		i = 1
	}
	for i < int(s.len) {
		if s.str[i] < `0` || s.str[i] > `9` {
			return false
		}
		i = i + 1
	}
	return true
}

// clone returns a heap copy of `s`.
pub fn (s string) clone(a mem.Allocator) string {
	n := int(s.len)
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(n + 1))
	mem.memcpy(new_str, s.str, n)
	new_str[n] = 0
	return string{str: new_str, len: n}
}

// bytestr returns a `string` copy of the bytes in `b`.
pub fn (b []u8) bytestr(a mem.Allocator) string {
	n := b.len
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(n + 1))
	if n > 0 {
		mem.memcpy(new_str, b.data, n)
	}
	new_str[n] = 0
	return string{str: new_str, len: n}
}

// to_upper returns a heap copy of `s` with ASCII lowercase letters uppercased.
pub fn (s string) to_upper(a mem.Allocator) string {
	n := int(s.len)
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(n + 1))
	for i := 0; i < n; i++ {
		c := s.str[i]
		if c >= u8(97) && c <= u8(122) {
			new_str[i] = c - u8(32)
		} else {
			new_str[i] = c
		}
	}
	new_str[n] = 0
	return string{str: new_str, len: n}
}

// capitalize returns the string with the first character capitalized.
// NOTE: capitalize is not UTF-8 aware, ASCII only
pub fn (s string) capitalize(a mem.Allocator) string {
	n := int(s.len)
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(n + 1))
	mem.memcpy(new_str, s.str, n)
	new_str[n] = 0
	if n > 0 && new_str[0] >= u8(97) && new_str[0] <= u8(122) {
		new_str[0] = new_str[0] - u8(32)
	}
	return string{str: new_str, len: n}
}

// starts_with_capital returns `true` if the first character of the string is a capital ASCII / Latin letter.
pub fn (s string) starts_with_capital() bool {
	if s.len == 0 || !s.str[0].is_capital() {
		return false
	}
	return true
}

// camel_to_snake convert string from camelCase to snake_case.
pub fn (s string) camel_to_snake(a mem.Allocator) string {
	n := int(s.len)
	if n <= 1 {
		return s.to_lower(a)
	}
	alloc :: __pick_allocator(a, context.@allocator)
	b := alloc.alloc(u64(2 * n + 1))

	pos := 2
	prev_is_upper := false
	if s.str[0].is_capital() {
		b[0] = s.str[0] + u8(32)
		if s.str[1].is_capital() {
			prev_is_upper = true
			b[1] = s.str[1] + u8(32)
		} else {
			b[1] = s.str[1]
		}
	} else {
		b[0] = s.str[0]
		if s.str[1].is_capital() {
			prev_is_upper = true
			if s.str[0] != `_` && n > 2 && !s.str[2].is_capital() {
				b[1] = u8(95) // `_`
				b[2] = s.str[1] + u8(32)
				pos = 3
			} else {
				b[1] = s.str[1] + u8(32)
			}
		} else {
			b[1] = s.str[1]
		}
	}
	for i := 2; i < n; i++ {
		c := s.str[i]
		c_is_upper := c.is_capital()
		// `aBcd == a_bcd` || `ABcd == ab_cd`
		if ((c_is_upper && !prev_is_upper) || (!c_is_upper && prev_is_upper && s.str[i - 2].is_capital())) && c != `_` {
			if b[pos - 1] != `_` {
				b[pos] = u8(95) // `_`
				pos = pos + 1
			}
		}
		lower_c := if c_is_upper { c + u8(32) } else { c }
		b[pos] = lower_c
		prev_is_upper = c_is_upper
		pos = pos + 1
	}
	b[pos] = 0
	return string{str: b, len: pos}
}

// to_lower returns a heap copy of `s` with ASCII uppercase letters lowercased.
pub fn (s string) to_lower(a mem.Allocator) string {
	n := int(s.len)
	alloc :: __pick_allocator(a, context.@allocator)
	new_str := alloc.alloc(u64(n + 1))
	for i := 0; i < n; i++ {
		c := s.str[i]
		if c >= u8(65) && c <= u8(90) {
			new_str[i] = c + u8(32)
		} else {
			new_str[i] = c
		}
	}
	new_str[n] = 0
	return string{str: new_str, len: n}
}

// __str_join concatenates all `parts` into one (heap allocated) string with a single allocation.
// NOTE: this is used for CAT desugaring of string interpolation (`'${a}${b}'`) and generated `str()` methods.
// `parts` is read only and not freed...
fn __str_join(parts []string, al mem.Allocator) string {
	alloc :: __pick_allocator(al, context.@allocator)
	total := 0
	for p in parts {
		total = total + int(p.len)
	}
	buf := alloc.alloc(u64(total + 1))
	off := 0
	for p in parts {
		plen :: int(p.len)
		if plen > 0 {
			mem.memcpy(buf + off, p.str, plen)
			off = off + plen
		}
	}
	buf[total] = 0
	return string{str: buf, len: u32(total)}
}

// __str_join_and_free joins `parts` like `__str_join`, then free the parts `to_free`.
//  NOTE: `parts` are generated by the CAT desugaring of string interpolation.
// They are allocated via `context.@allocator`, hence the not freed via `al`...
fn __str_join_and_free(parts []string, to_free []int, al mem.Allocator) string {
	r :: __str_join(parts, al)
	for i in to_free {
		context.@allocator.free(parts[i].str)
	}
	return r
}

// join concatenates all `parts` into one (heap allocated) string with a single allocation via `a`
pub fn join(parts ...string, a mem.Allocator) string {
	return __str_join(parts, a)
}

// join concatenates the `[]string` elements a (heap allocated) `string` separated by `sep`.
pub fn (sa []string) join(sep string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	sep_len := int(sep.len)
	total := 0
	for i := 0; i < sa.len; i = i + 1 {
		total = total + int(sa[i].len)
	}
	if sa.len > 1 {
		total = total + sep_len * (sa.len - 1)
	}
	buf := alloc.alloc(u64(total + 1))
	off := 0
	for i := 0; i < sa.len; i = i + 1 {
		if i > 0 && sep_len > 0 {
			mem.memcpy(buf + off, sep.str, isize(sep_len))
			off = off + sep_len
		}
		s :: sa[i]
		plen :: int(s.len)
		if plen > 0 {
			mem.memcpy(buf + off, s.str, isize(plen))
			off = off + plen
		}
	}
	buf[total] = 0
	return string{str: buf, len: u32(total)}
}

// StrBuilder is a small growable byte buffer the CAT uses to build strings for generated `str()` methods.
// Done like this to avoid `strings` import. Free it with the `__sb_free()` function when done.
pub struct StrBuilder {
	data      &u8
	len       int
	cap       int
	allocator mem.Allocator
}

// __sb_new returns an empty builder.
fn __sb_new(a mem.Allocator) StrBuilder {
	alloc :: __pick_allocator(a, context.@allocator)
	return StrBuilder{
		data:      nil
		len:       0
		cap:       0
		allocator: alloc
	}
}

// __sb_ensure ensures the builder's capacity has space for at least `extra` bytes.
fn __sb_ensure(b &StrBuilder, extra int) {
	need :: b.len + extra
	if b.cap >= need {
		return
	}
	new_cap := if b.cap > 0 { b.cap } else { 16 }
	for new_cap < need {
		new_cap = new_cap * 2
	}
	new_data := &u8(b.allocator.alloc(u64(new_cap)))
	if b.data != nil {
		if b.len > 0 {
			mem.memcpy(new_data, b.data, isize(b.len))
		}
		b.allocator.free(b.data)
	}
	b.data = new_data
	b.cap = new_cap
}

// __sb_write appends the bytes of `s` to the builder.
fn __sb_write(b &StrBuilder, s string) {
	n :: int(s.len)
	if n == 0 {
		return
	}
	__sb_ensure(b, n)
	mem.memcpy(b.data + b.len, s.str, isize(n))
	b.len = b.len + n
}

// __sb_write_and_free appends the bytes of `s`, then frees `s` via the builder's own allocator.
fn __sb_write_and_free(b &StrBuilder, s string) {
	__sb_write(b, s)
	b.allocator.free(s.str)
}

// __sb_write_indented_and_free appends `s` with two spaces added after each newline
fn __sb_write_indented_and_free(b &StrBuilder, s string) {
	n :: int(s.len)
	start := 0
	i := 0
	for i < n {
		if s[i] == `\n` {
			seg := (i + 1) - start
			__sb_ensure(b, seg)
			mem.memcpy(b.data + b.len, s.str + start, isize(seg))
			b.len = b.len + seg
			__sb_write(b, '  ')
			start = i + 1
		}
		i = i + 1
	}
	if start < n {
		rest := n - start
		__sb_ensure(b, rest)
		mem.memcpy(b.data + b.len, s.str + start, isize(rest))
		b.len = b.len + rest
	}
	b.allocator.free(s.str)
}

// __sb_finish returns the builder's bytes as a NUL-terminated string allocated via `a`.
fn __sb_finish(b &StrBuilder, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf := alloc.alloc(u64(b.len + 1))
	if b.len > 0 {
		mem.memcpy(buf, b.data, isize(b.len))
	}
	buf[b.len] = 0
	return string{str: buf, len: u32(b.len)}
}

// __sb_free releases the builder's backing buffer.
fn __sb_free(b &StrBuilder) {
	if b.data != nil {
		b.allocator.free(b.data)
		b.data = nil
		b.len = 0
		b.cap = 0
	}
}
