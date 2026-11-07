// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import strings

// start_response starts a response in `b` with `s` status line.
pub fn start_response(b strings.Builder, v Version, s Status) {
	b.write_string(v.name())
	b.write_u8(u8(` `))
	b.write_int(s.code())
	b.write_u8(u8(` `))
	b.write_string(s.reason())
	b.write_string('\r\n')
}

// add_header adds one header field to `b`.
// NOTE: use `add_header_checked` for value from a request
pub fn add_header(b strings.Builder, name string, value string) {
	b.write_string(name)
	b.write_string(': ')
	b.write_string(value)
	b.write_string('\r\n')
}

// add_header_checked adds one header field to `b`, or returns `false` if `value` contains CR, LF or NUL.
pub fn add_header_checked(b strings.Builder, name string, value string) bool {
	if !is_header_value_safe(value) {
		return false
	}
	add_header(b, name, value)
	return true
}

fn is_header_value_safe(value string) bool {
	for i in 0..int(value.len) {
		c :: value.at(i)
		if c == u8(13) || c == u8(10) || c == u8(0) {
			return false
		}
	}
	return true
}

// add_header_i64 adds header field with a numeric value to `b`.
pub fn add_header_i64(b strings.Builder, name string, value i64) {
	b.write_string(name)
	b.write_string(': ')
	b.write_i64(value)
	b.write_string('\r\n')
}

// end_head ends response head in `b` with an empty line.
pub fn end_head(b strings.Builder) {
	b.write_string('\r\n')
}

@[params]
pub struct ResponseOpts {
	status       Status = Status.ok
	content_type string = 'text/plain; charset=utf-8'
	date         string // `Date` value, left out if empty
	server       string // `Server` value, left out if empty
	keep_alive   bool = true
	head_only    bool // for `HEAD` only request
	extra        string // raw header lines to add, each ending in CRLF
}

fn write_head(b strings.Builder, v Version, n int, o ResponseOpts) {
	start_response(b, v, o.status)
	if o.date.len > 0 {
		add_header(b, 'Date', o.date)
	}
	if o.server.len > 0 {
		add_header(b, 'Server', o.server)
	}
	if o.status.has_body() {
		if o.content_type.len > 0 {
			add_header(b, 'Content-Type', o.content_type)
		}
		add_header_i64(b, 'Content-Length', i64(n))
	}
	if o.keep_alive {
		if v == .http_1_0 {
			add_header(b, 'Connection', 'keep-alive')
		}
	} else {
		add_header(b, 'Connection', 'close')
	}
	if o.extra.len > 0 {
		b.write_string(o.extra)
	}
	end_head(b)
}

// write_response writes a complete response with `n` body bytes from `body` to `b`, within `Content-Length`.
pub fn write_response(b strings.Builder, v Version, body &u8, n int, o ResponseOpts) {
	write_head(b, v, n, o)
	if !o.head_only && o.status.has_body() && n > 0 {
		b.write_ptr(body, n)
	}
}

// write_text writes a complete response including `body` payload.
pub fn write_text(b strings.Builder, v Version, body string, o ResponseOpts) {
	write_response(b, v, body.str, int(body.len), o)
}

// write_error writes an error response for `o.status` with status only body.
// Body is HTML if `o.content_type` starts with `text/html`, else plain text.
pub fn write_error(b strings.Builder, v Version, o ResponseOpts) {
	s :: o.status
	html_start :: '<!doctype html><title>'
	html_end :: '</title>'
	is_html :: o.content_type.starts_with('text/html')
	// body is `<code> <reason>\n` status code has 3 digits
	n := 3 + 1 + int(s.reason().len) + 1
	if is_html {
		n += int(html_start.len) + int(html_end.len)
	}
	write_head(b, v, n, o)
	if o.head_only || !s.has_body() {
		return
	}
	if is_html {
		b.write_string(html_start)
	}
	b.write_int(s.code())
	b.write_u8(u8(` `))
	b.write_string(s.reason())
	if is_html {
		b.write_string(html_end)
	}
	b.write_u8(u8(`\n`))
}

// write_redirect writes a response with a redirect status `o.status` to `location`.
// write_redirect returns `false` if `location` contains CR, LF or NUL.
pub fn write_redirect(b strings.Builder, v Version, location string, o ResponseOpts) bool {
	if !is_header_value_safe(location) {
		return false
	}
	start_response(b, v, o.status)
	if o.date.len > 0 {
		add_header(b, 'Date', o.date)
	}
	if o.server.len > 0 {
		add_header(b, 'Server', o.server)
	}
	add_header(b, 'Location', location)
	add_header_i64(b, 'Content-Length', i64(0))
	if !o.keep_alive {
		add_header(b, 'Connection', 'close')
	} else if v == .http_1_0 {
		add_header(b, 'Connection', 'keep-alive')
	}
	if o.extra.len > 0 {
		b.write_string(o.extra)
	}
	end_head(b)
	return true
}

// write_continue writes the `100 Continue` interim response.
pub fn write_continue(b strings.Builder, v Version) {
	start_response(b, v, .continue_)
	end_head(b)
}
