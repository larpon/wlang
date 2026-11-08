// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

pub c_max_headers :: 48

pub struct Slice {
	off int
	len int
}

// is_empty returns `true` if `s` is zero bytes long.
pub fn (s &Slice) is_empty() bool {
	return s.len == 0
}

// raw_str returns `n` bytes at `p` as a `string` borrowing that memory.
// NOTE: result is NOT NUL terminated and is only valid while `p` is valid
pub fn raw_str(p &u8, n int) string {
	return string{
		str: p
		len: u32(n)
	}
}

// slice_str returns bytes `s` of `buf` as a `string`.
// NOTE: returned memory is borrowed
pub fn slice_str(buf &u8, s Slice) string {
	return raw_str(buf + s.off, s.len)
}

// slice_clone returns a NUL terminated copy of bytes `s` of `buf`, allocated via `a`.
pub fn slice_clone(buf &u8, s Slice, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	p := &u8(alloc.alloc(u64(s.len + 1)))
	if s.len > 0 {
		mem.memcpy(p, buf + s.off, isize(s.len))
	}
	p[s.len] = 0
	return raw_str(p, s.len)
}

// slice_eq returns `true` if bytes `s` of `buf` equal `text`.
pub fn slice_eq(buf &u8, s Slice, text string) bool {
	if s.len != int(text.len) {
		return false
	}
	return mem.memcmp(buf + s.off, text.str, isize(s.len)) == 0
}

// slice_eq_ci returns `true` if bytes `s` of `buf` equal `text`, ignoring ASCII case.
pub fn slice_eq_ci(buf &u8, s Slice, text string) bool {
	if s.len != int(text.len) {
		return false
	}
	for i in 0..s.len {
		if buf[s.off + i].to_lower() != text.at(i).to_lower() {
			return false
		}
	}
	return true
}

// slice_starts_with returns `true` if bytes `s` of `buf` start with `text`.
pub fn slice_starts_with(buf &u8, s Slice, text string) bool {
	n :: int(text.len)
	if s.len < n {
		return false
	}
	return mem.memcmp(buf + s.off, text.str, isize(n)) == 0
}

// slice_contains_ci returns `true` if `text` appears anywhere in `s`, ignoring ASCII case.
// NOTE: use `slice_has_token_ci` for comma separated field values like `Connection: keep-alive, Upgrade`
pub fn slice_contains_ci(buf &u8, s Slice, text string) bool {
	n :: int(text.len)
	if n == 0 || s.len < n {
		return false
	}
	stop :: s.len - n
	for i in 0..stop + 1 {
		hit := true
		for j in 0..n {
			if buf[s.off + i + j].to_lower() != text.at(j).to_lower() {
				hit = false
				break
			}
		}
		if hit {
			return true
		}
	}
	return false
}

// next_list_item sets `item` to the next comma separated element of `s` at or after `pos`, without surrounding spaces and tabs.
pub fn next_list_item(buf &u8, s Slice, pos &int, item &Slice) bool {
	end :: s.off + s.len
	if *pos < s.off {
		*pos = s.off
	}
	for *pos < end {
		start :: *pos
		i := start
		for i < end && buf[i] != u8(`,`) {
			i++
		}
		*pos = i + 1
		element :: trim_ws(buf, Slice{off: start, len: i - start})
		if element.len > 0 {
			*item = element
			return true
		}
	}
	return false
}

// slice_has_token_ci returns `true` if the comma separated list `s` contains `token`, ignoring ASCII case.
pub fn slice_has_token_ci(buf &u8, s Slice, token string) bool {
	pos := s.off
	item := Slice{}
	for next_list_item(buf, s, &pos, &item) {
		if slice_eq_ci(buf, item, token) {
			return true
		}
	}
	return false
}

// is_tchar returns `true` if `c` may appear in an RFC 9110 token.
pub fn is_tchar(c u8) bool {
	if (c >= u8(`a`) && c <= u8(`z`)) || (c >= u8(`A`) && c <= u8(`Z`)) || (c >= u8(`0`) && c <= u8(`9`)) {
		return true
	}
	specials :: '!#$%&\'*+-.^_`|~'
	for i in 0..int(specials.len) {
		if specials.at(i) == c {
			return true
		}
	}
	return false
}

$load './status.w'
$load './method.w'
$load './url.w'
$load './mime.w'
$load './date.w'
$load './request.w'
$load './response.w'
$load './chunked.w'
$load './header.w'
$load './cookie.w'
$load './client.w'
