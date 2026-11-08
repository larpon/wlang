// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

// net.urllib parses URLs and escapes query and path components per RFC 3986.
// Parts ported from V's module see examples/ports/v/LICENSE

enum EncodingMode {
	encode_path
	encode_path_segment
	encode_host
	encode_zone
	encode_user_password
	encode_query_component
	encode_fragment
}

fn view(s string, from int, to int) string {
	return string{
		str: s.str + from
		len: u32(to - from)
	}
}

fn free_str(s string, a mem.Allocator) {
	if s.str != nil {
		a.free(s.str)
	}
}

fn last_index_u8(s string, c u8) int {
	i := int(s.len) - 1
	for i >= 0 {
		if s.at(i) == c {
			return i
		}
		i--
	}
	return -1
}

fn hex_value(c u8) u8 {
	if c >= u8(`0`) && c <= u8(`9`) {
		return c - u8(`0`)
	}
	if c >= u8(`a`) && c <= u8(`f`) {
		return c - u8(`a`) + 10
	}
	if c >= u8(`A`) && c <= u8(`F`) {
		return c - u8(`A`) + 10
	}
	return 0
}

// should_escape returns `true` if `c` is escaped in the URL part `mode`, per RFC 3986.
fn should_escape(c u8, mode EncodingMode) bool {
	if c.is_letter() || c.is_digit() {
		return false
	}
	if mode == .encode_host || mode == .encode_zone {
		// RFC 3986 3.2.2 sub-delims of a reg-name, `:` for a port, `[` `]` for IPv6 and `<` `>` `"`,
		// which `parse` rejects if they are escaped
		if '!$&\\()*+,;=:[]<>"'.contains_u8(c) {
			return false
		}
	}
	if '-_.~'.contains_u8(c) {
		return false
	}
	if '$&+,/:;=?@'.contains_u8(c) {
		// RFC 3986 2.2 reserved characters, some URL parts allow some of them unescaped
		match mode {
			.encode_path {
				return c == u8(`?`)
			}
			.encode_path_segment {
				return c == u8(`/`) || c == u8(`;`) || c == u8(`,`) || c == u8(`?`)
			}
			.encode_user_password {
				return c == u8(`@`) || c == u8(`/`) || c == u8(`?`) || c == u8(`:`)
			}
			.encode_query_component {
				return true
			}
			.encode_fragment {
				return false
			}
			else {}
		}
	}
	if mode == .encode_fragment && '!()*'.contains_u8(c) {
		return false
	}
	return true
}

// query_unescape returns `s` with all `%AB` escapes decoded and `+` as a space, allocated via `a`.
// query_unescape returns an error if a `%` is not followed by two hexadecimal digits.
pub fn query_unescape(s string, a mem.Allocator) !string {
	return unescape(s, .encode_query_component, a)
}

// path_unescape returns `s` with all `%AB` escapes decoded, allocated via `a`. Unlike `query_unescape`,
// a `+` stays a `+`. It returns an error if a `%` is not followed by two hexadecimal digits.
pub fn path_unescape(s string, a mem.Allocator) !string {
	return unescape(s, .encode_path_segment, a)
}

// is_lone_percent returns `true` if the `%` at `i` of `s` is no escape, which a query component keeps as is.
fn is_lone_percent(s string, i int, mode EncodingMode) bool {
	is_escape :: i + 2 < int(s.len) && s.at(i + 1).is_hex_digit() && s.at(i + 2).is_hex_digit()
	return !is_escape && mode == .encode_query_component && i + 1 < int(s.len)
}

fn unescape(s string, mode EncodingMode, a mem.Allocator) !string {
	alloc :: __pick_allocator(a, context.@allocator)
	n :: int(s.len)
	i := 0
	for i < n {
		c :: s.at(i)
		if c == u8(`%`) {
			if is_lone_percent(s, i, mode) {
				i += 2 // the `%` and the byte after it stay as they are
				continue
			}
			if i + 2 >= n || !s.at(i + 1).is_hex_digit() || !s.at(i + 2).is_hex_digit() {
				end :: if i + 3 < n { i + 3 } else { n }
				return error('net.urllib.unescape: invalid URL escape (${view(s, i, end)})'@error)
			}
			// RFC 3986 allows `%` escapes in a host only for non ASCII bytes, RFC 6874 adds `%25` before a zone
			if mode == .encode_host && hex_value(s.at(i + 1)) < 8 && view(s, i, i + 3) != '%25' {
				return error('net.urllib.unescape: invalid URL escape (${view(s, i, i + 3)})'@error)
			}
			if mode == .encode_zone {
				decoded :: (hex_value(s.at(i + 1)) << 4) | hex_value(s.at(i + 2))
				if view(s, i, i + 3) != '%25' && decoded != u8(` `) && should_escape(decoded, .encode_host) {
					return error('net.urllib.unescape: invalid URL escape (${view(s, i, i + 3)})'@error)
				}
			}
			i += 3
			continue
		}
		if (mode == .encode_host || mode == .encode_zone) && c < u8(0x80) && should_escape(c, mode) {
			return error('net.urllib.unescape: invalid character in host name (${view(s, i, i + 1)})'@error)
		}
		i++
	}
	out := &u8(alloc.alloc(u64(n + 1)))
	written := 0
	i = 0
	for i < n {
		c :: s.at(i)
		if c == u8(`%`) && !is_lone_percent(s, i, mode) {
			out[written] = (hex_value(s.at(i + 1)) << 4) | hex_value(s.at(i + 2))
			i += 3
		} else if c == u8(`%`) {
			out[written] = c
			out[written + 1] = s.at(i + 1)
			written++
			i += 2
		} else if c == u8(`+`) && mode == .encode_query_component {
			out[written] = u8(` `)
			i++
		} else {
			out[written] = c
			i++
		}
		written++
	}
	out[written] = 0
	return string{
		str: out
		len: u32(written)
	}
}

// query_escape returns `s` escaped for a URL query, allocated via `a`.
pub fn query_escape(s string, a mem.Allocator) string {
	return escape(s, .encode_query_component, a)
}

// path_escape returns `s` escaped for a URL path segment, `/` included, allocated via `a`.
pub fn path_escape(s string, a mem.Allocator) string {
	return escape(s, .encode_path_segment, a)
}

fn write_escaped(b strings.Builder, s string, mode EncodingMode) {
	upper_hex :: '0123456789ABCDEF'
	for i in 0..int(s.len) {
		c :: s.at(i)
		if c == u8(` `) && mode == .encode_query_component {
			b.write_u8(u8(`+`))
		} else if should_escape(c, mode) {
			b.write_u8(u8(`%`))
			b.write_u8(upper_hex.at(int(c >> 4)))
			b.write_u8(upper_hex.at(int(c & 15)))
		} else {
			b.write_u8(c)
		}
	}
}

fn escape(s string, mode EncodingMode, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf := strings.new_builder(int(s.len) + 8, alloc)
	write_escaped(buf, s, mode)
	out := buf.clone(alloc)
	buf.free()
	return out
}

// Userinfo is the username and optional password of a URL. A zero `Userinfo` is no user.
pub struct Userinfo {
	username     string
	password     string
	has_password bool
}

// user returns a `Userinfo` with `username` and no password, allocated via `a`.
pub fn user(username string, a mem.Allocator) Userinfo {
	return Userinfo{
		username: username.clone(a)
	}
}

// free frees the strings of `u`, which were allocated via `a`.
pub fn (u &Userinfo) free(a mem.Allocator) {
	free_str(u.username, a)
	free_str(u.password, a)
	u.username = string{}
	u.password = string{}
	u.has_password = false
}

// is_empty returns `true` if `u` has neither a username nor a password.
pub fn (u &Userinfo) is_empty() bool {
	return u.username.len == 0 && u.password.len == 0
}

fn (u &Userinfo) clone(a mem.Allocator) Userinfo {
	if u.username.str == nil && u.password.str == nil {
		return Userinfo{}
	}
	return Userinfo{
		username:     u.username.clone(a)
		password:     u.password.clone(a)
		has_password: u.has_password
	}
}

fn (u &Userinfo) write_to(b strings.Builder) {
	write_escaped(b, u.username, .encode_user_password)
	if u.has_password {
		b.write_u8(u8(`:`))
		write_escaped(b, u.password, .encode_user_password)
	}
}

// URL is a parsed URL, `[scheme:][//[userinfo@]host][/]path[?query][#fragment]`, or
// `scheme:opaque[?query][#fragment]` if no `/` follows the scheme.
// `path` is decoded, `raw_path` contains its encoded form if that differs from the default encoding.
pub struct URL {
	scheme      string
	opaque      string // encoded opaque data
	user        Userinfo
	host        string // host or host:port
	path        string // relative paths may omit the leading slash
	raw_path    string // encoded path hint, see `escaped_path`
	force_query bool // append a `?` even if `raw_query` is empty
	raw_query   string // encoded query values, without `?`
	fragment    string // without `#`
	allocator   mem.Allocator
}

// free frees all strings of `u`.
pub fn (u &URL) free() {
	free_str(u.scheme, u.allocator)
	free_str(u.opaque, u.allocator)
	u.user.free(u.allocator)
	free_str(u.host, u.allocator)
	free_str(u.path, u.allocator)
	free_str(u.raw_path, u.allocator)
	free_str(u.raw_query, u.allocator)
	free_str(u.fragment, u.allocator)
	*u = URL{
		allocator: u.allocator
	}
}

// clone returns a copy of `u` allocated via `a`.
pub fn (u &URL) clone(a mem.Allocator) URL {
	alloc :: __pick_allocator(a, context.@allocator)
	return URL{
		scheme:      clone_or_zero(u.scheme, alloc)
		opaque:      clone_or_zero(u.opaque, alloc)
		user:        u.user.clone(alloc)
		host:        clone_or_zero(u.host, alloc)
		path:        clone_or_zero(u.path, alloc)
		raw_path:    clone_or_zero(u.raw_path, alloc)
		force_query: u.force_query
		raw_query:   clone_or_zero(u.raw_query, alloc)
		fragment:    clone_or_zero(u.fragment, alloc)
		allocator:   alloc
	}
}

fn clone_or_zero(s string, a mem.Allocator) string {
	return if s.str == nil { string{} } else { s.clone(a) }
}

// debug returns all fields of `u` in a readable form, allocated via `a`.
pub fn (u &URL) debug(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf := strings.new_builder(256, alloc)
	buf.write_string('URL{\n  scheme: ${u.scheme}\n  opaque: ${u.opaque}\n'@temp)
	buf.write_string('  user: ${u.user.username}:${u.user.password}\n  host: ${u.host}\n'@temp)
	buf.write_string('  path: ${u.path}\n  raw_path: ${u.raw_path}\n  force_query: ${u.force_query}\n'@temp)
	buf.write_string('  raw_query: ${u.raw_query}\n  fragment: ${u.fragment}\n}'@temp)
	out := buf.clone(alloc)
	buf.free()
	return out
}

struct SchemeSplit {
	scheme string
	rest   string
}

// split_by_scheme splits `rawurl` into a scheme `[a-zA-Z][a-zA-Z0-9+-.]*` and the rest.
fn split_by_scheme(rawurl string) !SchemeSplit {
	for i in 0..int(rawurl.len) {
		c :: rawurl.at(i)
		if c.is_letter() {
			continue
		}
		if c.is_digit() || c == u8(`+`) || c == u8(`-`) || c == u8(`.`) {
			if i == 0 {
				break
			}
			continue
		}
		if c == u8(`:`) {
			if i == 0 {
				return error('net.urllib.split_by_scheme: missing protocol scheme')
			}
			return SchemeSplit{
				scheme: view(rawurl, 0, i)
				rest:   view(rawurl, i + 1, int(rawurl.len))
			}
		}
		break
	}
	return SchemeSplit{
		rest: rawurl
	}
}

// parse parses `rawurl`, a relative or absolute URL, allocated via `a`.
// A host and path without a scheme are invalid, but do not always return an error.
pub fn parse(rawurl string, a mem.Allocator) !URL {
	hash :: rawurl.index_u8(u8(`#`))
	before := rawurl
	frag := string{}
	if hash >= 0 {
		before = view(rawurl, 0, hash)
		frag = view(rawurl, hash + 1, int(rawurl.len))
	}
	url := parse_url(before, false, a) or {
		return error('net.urllib.parse: failed parsing url[${err.msg()}] (${before})'@error)
	}
	if frag.len == 0 {
		return url
	}
	url.fragment = unescape(frag, .encode_fragment, url.allocator) or {
		url.free()
		return error('net.urllib.parse: failed parsing url[${err.msg()}] (${before})'@error)
	}
	return url
}

// parse_url parses `rawurl`, which is only an absolute URL or absolute path if `via_request`.
fn parse_url(rawurl string, via_request bool, a mem.Allocator) !URL {
	alloc :: __pick_allocator(a, context.@allocator)
	for i in 0..int(rawurl.len) {
		if rawurl.at(i) < u8(` `) || rawurl.at(i) == u8(0x7f) {
			return error('net.urllib.parse_url: invalid control character in URL')
		}
	}
	if rawurl.len == 0 && via_request {
		return error('net.urllib.parse_url: empty URL')
	}
	url := URL{
		allocator: alloc
	}
	if rawurl == '*' {
		url.path = rawurl.clone(alloc)
		return url
	}
	split :: split_by_scheme(rawurl)!
	url.scheme = split.scheme.to_lower(alloc)
	rest := split.rest
	if rest.ends_with('?') && rest.count('?') == 1 {
		url.force_query = true
		rest = view(rest, 0, int(rest.len) - 1)
	} else {
		question :: rest.index_u8(u8(`?`))
		if question >= 0 {
			url.raw_query = view(rest, question + 1, int(rest.len)).clone(alloc)
			rest = view(rest, 0, question)
		}
	}
	if !rest.starts_with('/') {
		if url.scheme.len > 0 {
			// RFC 3986 rootless paths are opaque
			url.opaque = rest.clone(alloc)
			return url
		}
		if via_request {
			url.free()
			return error('net.urllib.parse_url: invalid URI for request')
		}
		// RFC 3986 3.3 the first segment of a relative path reference can not contain a colon
		slash :: rest.index_u8(u8(`/`))
		first_segment :: if slash >= 0 { view(rest, 0, slash) } else { rest }
		if first_segment.contains_u8(u8(`:`)) {
			url.free()
			return error('net.urllib.parse_url: first path segment in URL cannot contain colon')
		}
	}
	if (url.scheme.len > 0 || !via_request) && !rest.starts_with('///') && rest.starts_with('//') && rest.len > 2 {
		after :: view(rest, 2, int(rest.len))
		slash :: after.index_u8(u8(`/`))
		authority := after
		rest = string{}
		if slash >= 0 {
			authority = view(after, 0, slash)
			rest = view(after, slash, int(after.len))
		}
		parse_authority(&url, authority) or {
			url.free()
			return err
		}
	}
	url.set_path(rest) or {
		url.free()
		return err
	}
	return url
}

// parse_authority parses `authority`, `[userinfo@]host[:port]`, into the user and host of `url`.
fn parse_authority(url &URL, authority string) ! {
	alloc :: url.allocator
	at :: last_index_u8(authority, u8(`@`))
	if at < 0 {
		url.host = parse_host(authority, alloc)!
		return
	}
	raw_user :: view(authority, 0, at)
	if !valid_userinfo(raw_user) {
		return error('net.urllib.parse_authority: invalid userinfo')
	}
	url.host = parse_host(view(authority, at + 1, int(authority.len)), alloc)!
	colon :: raw_user.index_u8(u8(`:`))
	name :: if colon >= 0 { view(raw_user, 0, colon) } else { raw_user }
	password :: if colon >= 0 { view(raw_user, colon + 1, int(raw_user.len)) } else { string{} }
	url.user.username = unescape(name, .encode_user_password, alloc)!
	if password.len > 0 {
		url.user.password = unescape(password, .encode_user_password, alloc)!
		url.user.has_password = true
	}
}

// parse_host parses `host`, an authority without user information, `host[:port]`.
fn parse_host(host string, a mem.Allocator) !string {
	if host.len > 0 && host.at(0) == u8(`[`) {
		// RFC 3986 and RFC 6874 IP literal, like `[fe80::1]`, `[fe80::1%25en0]` or `[fe80::1]:80`
		close :: last_index_u8(host, u8(`]`))
		if close < 0 {
			return error("net.urllib.parse_host: missing ']' in host")
		}
		colon_port :: view(host, close + 1, int(host.len))
		if !valid_optional_port(colon_port) {
			return error('net.urllib.parse_host: invalid port ${colon_port} after host'@error)
		}
		// RFC 6874 `%25` starts a zone identifier, which allows other escapes than the host
		if zone := view(host, 0, close).index('%25') {
			host_part :: unescape(view(host, 0, zone), .encode_host, a)!
			zone_part :: unescape(view(host, zone, close), .encode_zone, a) or {
				free_str(host_part, a)
				return err
			}
			port_part :: unescape(view(host, close, int(host.len)), .encode_host, a) or {
				free_str(host_part, a)
				free_str(zone_part, a)
				return err
			}
			out :: '${host_part}${zone_part}${port_part}'@(a)
			free_str(host_part, a)
			free_str(zone_part, a)
			free_str(port_part, a)
			return out
		}
	} else {
		colon :: last_index_u8(host, u8(`:`))
		if colon >= 0 {
			colon_port :: view(host, colon, int(host.len))
			if !valid_optional_port(colon_port) {
				return error('net.urllib.parse_host: invalid port ${colon_port} after host'@error)
			}
		}
	}
	return unescape(host, .encode_host, a)
}

// set_path sets `path` to the decoded `p` and `raw_path` to `p` if that differs from the default encoding.
// It returns an error if `p` contains a malformed escape.
pub fn (u &URL) set_path(p string) ! {
	path :: unescape(p, .encode_path, u.allocator)!
	escaped :: escape(path, .encode_path, u.allocator)
	raw_path :: if p == escaped { string{} } else { p.clone(u.allocator) }
	free_str(escaped, u.allocator)
	free_str(u.path, u.allocator)
	free_str(u.raw_path, u.allocator)
	u.path = path
	u.raw_path = raw_path
}

// escaped_path returns the escaped form of `path`, `raw_path` if it is a valid one, allocated via `a`.
pub fn (u &URL) escaped_path(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	if u.raw_path.len > 0 && valid_encoded_path(u.raw_path) {
		decoded := unescape(u.raw_path, .encode_path, alloc) or { return ''.clone(alloc) }
		free_str(decoded, alloc)
		return u.raw_path.clone(alloc)
	}
	if u.path == '*' {
		return u.path.clone(alloc)
	}
	return escape(u.path, .encode_path, alloc)
}

// valid_encoded_path returns `true` if `s` contains no bytes that path encoding escapes.
fn valid_encoded_path(s string) bool {
	for i in 0..int(s.len) {
		c :: s.at(i)
		// RFC 3986 appendix A pchar sub-delims, `:`, `@`, `[` `]` that browsers keep, and escapes
		if '!$&\\()*+,;=:@[]%'.contains_u8(c) {
			continue
		}
		if should_escape(c, .encode_path) {
			return false
		}
	}
	return true
}

// valid_optional_port returns `true` if `port` is empty or a `:` followed by digits.
fn valid_optional_port(port string) bool {
	if port.len == 0 {
		return true
	}
	if port.at(0) != u8(`:`) {
		return false
	}
	for i in 1..int(port.len) {
		if !port.at(i).is_digit() {
			return false
		}
	}
	return true
}

// str returns `u` as a URL string, `scheme:opaque?query#fragment` or
// `scheme://userinfo@host/path?query#fragment`, allocated via `a`. Parts `u` does not have are left out.
pub fn (u &URL) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf := strings.new_builder(64, alloc)
	if u.scheme.len > 0 {
		buf.write_string(u.scheme)
		buf.write_u8(u8(`:`))
	}
	if u.opaque.len > 0 {
		buf.write_string(u.opaque)
	} else {
		has_user :: !u.user.is_empty()
		if u.scheme.len > 0 || u.host.len > 0 || has_user {
			if u.host.len > 0 || u.path.len > 0 || has_user {
				buf.write_string('//')
			}
			if has_user {
				u.user.write_to(buf)
				buf.write_u8(u8(`@`))
			}
			if u.host.len > 0 {
				write_escaped(buf, u.host, .encode_host)
			}
		}
		path :: u.escaped_path(alloc)
		if path.len > 0 && path.at(0) != u8(`/`) && u.host.len > 0 {
			buf.write_u8(u8(`/`))
		}
		if buf.len == 0 {
			// RFC 3986 4.2 a first segment with a colon would read as a scheme, `./` keeps it a path
			colon :: path.index_u8(u8(`:`))
			if colon >= 0 && view(path, 0, colon).index_u8(u8(`/`)) < 0 {
				buf.write_string('./')
			}
		}
		buf.write_string(path)
		free_str(path, alloc)
	}
	if u.force_query || u.raw_query.len > 0 {
		buf.write_u8(u8(`?`))
		buf.write_string(u.raw_query)
	}
	if u.fragment.len > 0 {
		buf.write_u8(u8(`#`))
		write_escaped(buf, u.fragment, .encode_fragment)
	}
	out := buf.clone(alloc)
	buf.free()
	return out
}

// resolve_path applies the `.` and `..` segments of `ref` to `base` per RFC 3986, allocated via `a`.
fn resolve_path(base string, ref string, a mem.Allocator) string {
	full := strings.new_builder(int(base.len) + int(ref.len), a)
	if ref.len == 0 {
		full.write_string(base)
	} else if ref.at(0) != u8(`/`) {
		full.write_string(view(base, 0, last_index_u8(base, u8(`/`)) + 1))
		full.write_string(ref)
	} else {
		full.write_string(ref)
	}
	if full.len == 0 {
		full.free()
		return ''.clone(a)
	}
	full_path :: full.str_view()
	segments := []string{@allocator: a}
	start := 0
	for i in 0..int(full_path.len) + 1 {
		if i < int(full_path.len) && full_path.at(i) != u8(`/`) {
			continue
		}
		segment :: view(full_path, start, i)
		start = i + 1
		if segment == '.' {
			continue
		}
		if segment == '..' {
			if segments.len > 0 {
				segments.pop()
			}
			continue
		}
		segments << segment
	}
	last :: view(full_path, last_index_u8(full_path, u8(`/`)) + 1, int(full_path.len))
	joined := strings.new_builder(int(full_path.len) + 1, a)
	for i in 0..segments.len {
		if i > 0 {
			joined.write_u8(u8(`/`))
		}
		joined.write_string(segments[i])
	}
	if last == '.' || last == '..' {
		joined.write_u8(u8(`/`))
	}
	// the result starts with exactly one `/`
	from := 0
	for from < joined.len && joined.str_view().at(from) == u8(`/`) {
		from++
	}
	out := '/${view(joined.str_view(), from, joined.len)}'@(a)
	joined.free()
	segments.free()
	full.free()
	return out
}

// is_abs returns `true` if `u` has a scheme.
pub fn (u &URL) is_abs() bool {
	return u.scheme.len > 0
}

// parse parses `ref` and resolves it against `u`, see `resolve_reference`.
pub fn (u &URL) parse(ref string, a mem.Allocator) !URL {
	ref_url := parse(ref, a)!
	out := u.resolve_reference(&ref_url, a) or {
		ref_url.free()
		return err
	}
	ref_url.free()
	return out
}

// resolve_reference resolves `ref` against base `u` per RFC 3986 5.2 into a new URL allocated via `a`.
// It returns a copy of `ref` resolved on its own if `ref` is absolute.
pub fn (u &URL) resolve_reference(ref &URL, a mem.Allocator) !URL {
	alloc :: __pick_allocator(a, context.@allocator)
	url := ref.clone(alloc)
	if ref.scheme.len == 0 {
		free_str(url.scheme, alloc)
		url.scheme = clone_or_zero(u.scheme, alloc)
	}
	if ref.scheme.len > 0 || ref.host.len > 0 || !ref.user.is_empty() {
		ref_path :: ref.escaped_path(alloc)
		resolved :: resolve_path(ref_path, '', alloc)
		free_str(ref_path, alloc)
		url.set_path(resolved) or {
			free_str(resolved, alloc)
			url.free()
			return err
		}
		free_str(resolved, alloc)
		return url
	}
	if ref.opaque.len > 0 {
		url.user.free(alloc)
		free_str(url.host, alloc)
		free_str(url.path, alloc)
		url.host = string{}
		url.path = string{}
		return url
	}
	if ref.path.len == 0 && ref.raw_query.len == 0 {
		free_str(url.raw_query, alloc)
		url.raw_query = clone_or_zero(u.raw_query, alloc)
		if ref.fragment.len == 0 {
			free_str(url.fragment, alloc)
			url.fragment = clone_or_zero(u.fragment, alloc)
		}
	}
	free_str(url.host, alloc)
	url.host = clone_or_zero(u.host, alloc)
	url.user.free(alloc)
	url.user = u.user.clone(alloc)
	base_path :: u.escaped_path(alloc)
	ref_path :: ref.escaped_path(alloc)
	resolved :: resolve_path(base_path, ref_path, alloc)
	free_str(base_path, alloc)
	free_str(ref_path, alloc)
	url.set_path(resolved) or {
		free_str(resolved, alloc)
		url.free()
		return err
	}
	free_str(resolved, alloc)
	return url
}

// query returns the values of `raw_query`, allocated via `a`, without the malformed pairs.
pub fn (u &URL) query(a mem.Allocator) Values {
	values := make_values(a)
	values.add_query(u.raw_query)
	return values
}

// request_uri returns the encoded `path?query` or `opaque?query` of `u` for an HTTP request, allocated via `a`.
pub fn (u &URL) request_uri(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf := strings.new_builder(64, alloc)
	if u.opaque.len == 0 {
		path :: u.escaped_path(alloc)
		buf.write_string(if path.len == 0 { '/' } else { path })
		free_str(path, alloc)
	} else {
		if u.opaque.starts_with('//') {
			buf.write_string(u.scheme)
			buf.write_u8(u8(`:`))
		}
		buf.write_string(u.opaque)
	}
	if u.force_query || u.raw_query.len > 0 {
		buf.write_u8(u8(`?`))
		buf.write_string(u.raw_query)
	}
	out := buf.clone(alloc)
	buf.free()
	return out
}

// hostname returns `host` without a valid port and without the brackets of an IPv6 literal, allocated via `a`.
pub fn (u &URL) hostname(a mem.Allocator) string {
	return split_host_port(u.host).host.clone(a)
}

// port returns the port of `host` without its colon, or an empty string, allocated via `a`.
pub fn (u &URL) port(a mem.Allocator) string {
	return split_host_port(u.host).port.clone(a)
}

// HostPort is a host and port, as `split_host_port` returns them.
pub struct HostPort {
	host string
	port string
}

// split_host_port splits `hostport` into host and numeric port, both borrowing it. An invalid port stays
// part of the host. The brackets of an IPv6 literal are left out, the host is not checked.
pub fn split_host_port(hostport string) HostPort {
	host := hostport
	port := string{}
	colon :: last_index_u8(host, u8(`:`))
	if colon >= 0 && valid_optional_port(view(host, colon, int(host.len))) {
		port = view(host, colon + 1, int(host.len))
		host = view(host, 0, colon)
	}
	if host.len > 1 && host.at(0) == u8(`[`) && host.ends_with(']') {
		host = view(host, 1, int(host.len) - 1)
	}
	return HostPort{
		host: host
		port: port
	}
}

// valid_userinfo returns `true` if `s` contains only RFC 3986 3.2.1 userinfo bytes, unreserved,
// sub-delims, `:` and `%` escapes, and `@` for compatibility. Escapes are not checked.
pub fn valid_userinfo(s string) bool {
	for i in 0..int(s.len) {
		c :: s.at(i)
		if c.is_letter() || c.is_digit() || '-._:~!$&\\()*+,;=%@'.contains_u8(c) {
			continue
		}
		return false
	}
	return true
}

$load './values.w'
