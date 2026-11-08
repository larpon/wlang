// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import time

c_max_cookie_domain_len :: 255 // longest domain name a cookie accepts
c_max_cookie_label_len :: 63 // longest label of a cookie domain name

pub enum SameSite {
	same_site_not_set
	same_site_default_mode
	same_site_lax_mode
	same_site_strict_mode
	same_site_none_mode
}

// Cookie is an RFC 6265 HTTP Cookie
// NOTE: strings of a cookie from `read_cookies` or `read_set_cookies` is a view into the memory of `Header`!
pub struct Cookie {
	name        string
	value       string
	path        string
	domain      string
	expires     time.Time
	raw_expires string
	max_age     int // `0` leaves `Max-Age` out, below `0` writes `Max-Age=0`
	secure      bool
	http_only   bool
	same_site   SameSite
	raw         string // `Set-Cookie` value
	unparsed    []string
}

// free frees dynamic allocated memory of `c`.
pub fn (c &Cookie) free() {
	c.unparsed.free()
}

pub fn (c &Cookie) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	b := strings.new_builder(int(c.name.len + c.value.len + c.domain.len + c.path.len) + 110, alloc)
	if is_cookie_name_valid(c.name) {
		c.write_set_cookie(b)
	}
	out :: b.clone(alloc)
	b.free()
	return out
}

fn (c &Cookie) write_set_cookie(b strings.Builder) {
	b.write_string(c.name)
	b.write_u8(u8(`=`))
	write_cookie_value(b, c.value)
	if c.path.len > 0 {
		b.write_string('; path=')
		for i in 0..int(c.path.len) {
			if is_cookie_path_byte(c.path.at(i)) {
				b.write_u8(c.path.at(i))
			}
		}
	}
	if c.domain.len > 0 && is_cookie_domain_name(c.domain) {
		b.write_string('; domain=')
		b.write_string(if c.domain.at(0) == u8(`.`) { str_view(c.domain, 1, int(c.domain.len)) } else { c.domain })
	}
	if c.expires.year > 1600 {
		date := [c_date_len]u8{}
		n :: format_date(c.expires.unix_secs, &date[0], c_date_len)
		b.write_string('; expires=')
		b.write_ptr(&date[0], n)
	}
	if c.max_age > 0 {
		b.write_string('; Max-Age=')
		b.write_int(c.max_age)
	} else if c.max_age < 0 {
		b.write_string('; Max-Age=0')
	}
	if c.http_only {
		b.write_string('; HttpOnly')
	}
	if c.secure {
		b.write_string('; Secure')
	}
	match c.same_site {
		.same_site_not_set {}
		.same_site_default_mode { b.write_string('; SameSite') }
		.same_site_none_mode { b.write_string('; SameSite=None') }
		.same_site_lax_mode { b.write_string('; SameSite=Lax') }
		.same_site_strict_mode { b.write_string('; SameSite=Strict') }
	}
}

// sanitize_cookie_value returns `v` sanitized from bytes that cookie values should not contain.
pub fn sanitize_cookie_value(v string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	b := strings.new_builder(int(v.len) + 2, alloc)
	write_cookie_value(b, v)
	out :: b.clone(alloc)
	b.free()
	return out
}

fn write_cookie_value(b strings.Builder, v string) {
	first := -1
	last := -1
	for i in 0..int(v.len) {
		if is_cookie_value_byte(v.at(i)) {
			if first < 0 {
				first = i
			}
			last = i
		}
	}
	// spaces and commas seems to be common in the wild but should be quoted at the end
	is_quoted := v.contains_u8(u8(`;`))
	if first >= 0 {
		edges :: ' ,'
		is_quoted = is_quoted || edges.contains_u8(v.at(first)) || edges.contains_u8(v.at(last))
	}
	if is_quoted {
		b.write_u8(u8(`"`))
	}
	for i in 0..int(v.len) {
		if is_cookie_value_byte(v.at(i)) {
			b.write_u8(v.at(i))
		}
	}
	if is_quoted {
		b.write_u8(u8(`"`))
	}
}

// read_cookies returns the cookies of all `Cookie` fields of `h`, except if they match `filter`.
pub fn read_cookies(h &Header, filter string, a mem.Allocator) []Cookie {
	alloc :: __pick_allocator(a, context.@allocator)
	out := []Cookie{@allocator: alloc}
	for kv in h.fields {
		if !str_eq_ci(kv.key, 'cookie') {
			continue
		}
		line :: kv.value
		start := 0
		for start <= int(line.len) {
			end := start
			for end < int(line.len) && line.at(end) != u8(`;`) {
				end++
			}
			part :: trim_cookie_space(str_view(line, start, end))
			start = end + 1
			if part.len == 0 {
				continue
			}
			eq :: part.index_u8(u8(`=`))
			name :: if eq < 0 { part } else { str_view(part, 0, eq) }
			raw_value :: if eq < 0 { '' } else { str_view(part, eq + 1, int(part.len)) }
			if !is_cookie_name_valid(name) || (filter.len > 0 && filter != name) {
				continue
			}
			value :: parse_cookie_value(raw_value, true) or { continue }
			out << Cookie{
				name:     name
				value:    value
				unparsed: []string{@allocator: alloc}
			}
		}
	}
	return out
}

// read_set_cookies returns the valid cookies of all `Set-Cookie` fields of `h`.
pub fn read_set_cookies(h &Header, a mem.Allocator) []Cookie {
	alloc :: __pick_allocator(a, context.@allocator)
	out := []Cookie{@allocator: alloc}
	for kv in h.fields {
		if str_eq_ci(kv.key, 'set-cookie') {
			if c := parse_set_cookie(kv.value, alloc) {
				out << c
			}
		}
	}
	return out
}

fn parse_set_cookie(line string, a mem.Allocator) ?Cookie {
	semicolon := line.index_u8(u8(`;`))
	if semicolon < 0 {
		semicolon = int(line.len)
	}
	first :: trim_cookie_space(str_view(line, 0, semicolon))
	eq :: first.index_u8(u8(`=`))
	if eq < 0 {
		return none
	}
	name :: str_view(first, 0, eq)
	if !is_cookie_name_valid(name) {
		return none
	}
	c := Cookie{
		name:     name
		value:    parse_cookie_value(str_view(first, eq + 1, int(first.len)), true)?
		raw:      line
		unparsed: []string{@allocator: a}
	}
	start := semicolon + 1
	for start <= int(line.len) {
		end := start
		for end < int(line.len) && line.at(end) != u8(`;`) {
			end++
		}
		part :: trim_cookie_space(str_view(line, start, end))
		start = end + 1
		if part.len == 0 {
			continue
		}
		part_eq :: part.index_u8(u8(`=`))
		attr :: if part_eq < 0 { part } else { str_view(part, 0, part_eq) }
		raw_value :: if part_eq < 0 { '' } else { str_view(part, part_eq + 1, int(part.len)) }
		value :: parse_cookie_value(raw_value, false) or {
			c.unparsed << part
			continue
		}
		if str_eq_ci(attr, 'samesite') {
			c.same_site = if str_eq_ci(value, 'lax') {
				SameSite.same_site_lax_mode
			} else if str_eq_ci(value, 'strict') {
				SameSite.same_site_strict_mode
			} else if str_eq_ci(value, 'none') {
				SameSite.same_site_none_mode
			} else {
				SameSite.same_site_default_mode
			}
		} else if str_eq_ci(attr, 'secure') {
			c.secure = true
		} else if str_eq_ci(attr, 'httponly') {
			c.http_only = true
		} else if str_eq_ci(attr, 'domain') {
			c.domain = value
		} else if str_eq_ci(attr, 'path') {
			c.path = value
		} else if str_eq_ci(attr, 'expires') {
			c.raw_expires = value
		} else if str_eq_ci(attr, 'max-age') {
			secs :: parse_max_age(value) or { continue }
			c.max_age = if secs <= 0 { -1 } else { secs }
		} else {
			c.unparsed << part
		}
	}
	return c
}

// parse_max_age returns the seconds of a `Max-Age` value, or `none` if it is not a number without leading zeros.
fn parse_max_age(value string) ?int {
	digits_from :: if value.len > 0 && value.at(0) == u8(`-`) { 1 } else { 0 }
	if int(value.len) == digits_from || int(value.len) - digits_from > 9 {
		return none
	}
	secs := 0
	for i in digits_from..int(value.len) {
		if !value.at(i).is_digit() {
			return none
		}
		secs = secs * 10 + int(value.at(i) - u8(`0`))
	}
	if secs != 0 && value.at(digits_from) == u8(`0`) {
		return none
	}
	return if digits_from == 1 { -secs } else { secs }
}

fn parse_cookie_value(raw string, allow_double_quote bool) ?string {
	value := raw
	if allow_double_quote && raw.len > 1 && raw.at(0) == u8(`"`) && raw.at(int(raw.len) - 1) == u8(`"`) {
		value = str_view(raw, 1, int(raw.len) - 1)
	}
	for i in 0..int(value.len) {
		if !is_cookie_value_byte(value.at(i)) {
			return none
		}
	}
	return value
}

// is_cookie_domain_name returns `true` if `s` is a valid cookie domain name.
pub fn is_cookie_domain_name(s string) bool {
	if s.len == 0 || s.len > c_max_cookie_domain_len {
		return false
	}
	name :: if s.at(0) == u8(`.`) { str_view(s, 1, int(s.len)) } else { s }
	last := u8(`.`)
	has_letter := false
	label_len := 0
	for i in 0..int(name.len) {
		c :: name.at(i)
		if c.is_letter() {
			has_letter = true
			label_len++
		} else if c.is_digit() {
			label_len++
		} else if c == u8(`-`) {
			if last == u8(`.`) {
				return false
			}
			label_len++
		} else if c == u8(`.`) {
			if last == u8(`.`) || last == u8(`-`) || label_len > c_max_cookie_label_len || label_len == 0 {
				return false
			}
			label_len = 0
		} else {
			return false
		}
		last = c
	}
	if last == u8(`-`) || label_len > c_max_cookie_label_len {
		return false
	}
	return has_letter
}

fn is_cookie_name_valid(name string) bool {
	if name.len == 0 {
		return false
	}
	for i in 0..int(name.len) {
		if name.at(i) < u8(33) || name.at(i) > u8(126) {
			return false
		}
	}
	return true
}

fn is_cookie_value_byte(c u8) bool {
	return c >= u8(0x20) && c < u8(0x7f) && c != u8(`"`) && c != u8(`;`) && c != u8(`\\`)
}

fn is_cookie_path_byte(c u8) bool {
	return c >= u8(0x20) && c < u8(0x7f) && c != u8(`;`)
}

fn trim_cookie_space(s string) string {
	start := 0
	end := int(s.len)
	for start < end && (s.at(start) == u8(` `) || s.at(start) == u8(9)) {
		start++
	}
	for end > start && (s.at(end - 1) == u8(` `) || s.at(end - 1) == u8(9)) {
		end--
	}
	return str_view(s, start, end)
}

fn str_view(s string, start int, end int) string {
	return raw_str(s.str + start, end - start)
}
