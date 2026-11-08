// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

pub enum Version {
	http_1_0
	http_1_1
}

pub fn (v Version) name() string {
	return match v {
		.http_1_0 { 'HTTP/1.0' }
		.http_1_1 { 'HTTP/1.1' }
	}
}

pub enum ParseResult {
	ok
	incomplete // head is not fully received
	bad_request
	uri_too_long
	too_many_headers
	length_required
	unsupported_version
	not_implemented
}

pub fn (p ParseResult) status() Status {
	return match p {
		.ok { .ok }
		.incomplete { .bad_request }
		.bad_request { .bad_request }
		.uri_too_long { .uri_too_long }
		.too_many_headers { .header_fields_too_large }
		.length_required { .length_required }
		.unsupported_version { .version_not_supported }
		.not_implemented { .not_implemented }
	}
}

pub struct HeaderField {
	name  Slice
	value Slice
}

// Request represents a parsed HTTP request head.
// NOTE: `Slice` / `buf` is memory the request borrows!
pub struct Request {
	buf             &u8
	method          Method
	target          Slice
	path            Slice
	query           Slice
	version         Version
	head_len        int
	content_length  i64 // `-1` == no body or a chunked one
	body            Slice // request body. Empty until fully received
	keep_alive      bool
	chunked         bool
	expect_continue bool
	scan_from       int // offset `parse` resumes from here
	nheaders        int
	headers         [c_max_headers]HeaderField
}

// new_request returns a heap allocated, empty `Request`, allocated via `a`.
pub fn new_request(a mem.Allocator) &Request {
	alloc :: __pick_allocator(a, context.@allocator)
	r := &Request{@allocator: alloc}
	r.reset()
	return r
}

// free_request frees `r`.
pub fn free_request(r &Request, a mem.Allocator) {
	alloc :: __pick_allocator(a, context.@allocator)
	alloc.free(&void(r))
}

// reset resets `r` for the next request on the same connection.
pub fn (r &Request) reset() {
	r.buf = nil
	r.method = .unknown
	r.target = Slice{}
	r.path = Slice{}
	r.query = Slice{}
	r.version = .http_1_1
	r.head_len = 0
	r.content_length = i64(-1)
	r.body = Slice{}
	r.keep_alive = true
	r.chunked = false
	r.expect_continue = false
	r.scan_from = 0
	r.nheaders = 0
}

// header_name returns the name of header at index `i`.
pub fn (r &Request) header_name(i int) Slice {
	return r.headers[i].name
}

// header_value returns value of header at index `i`.
pub fn (r &Request) header_value(i int) Slice {
	return r.headers[i].value
}

// header returns value of the first header `name`, ignoring ASCII case, or empty slices.
pub fn (r &Request) header(name string) Slice {
	i :: find_header(r.buf, &r.headers[0], r.nheaders, name, 0)
	if i < 0 {
		return Slice{}
	}
	return r.headers[i].value
}

// has_header returns `true` if `r` contains the header `name`.
pub fn (r &Request) has_header(name string) bool {
	return find_header(r.buf, &r.headers[0], r.nheaders, name, 0) >= 0
}

// header_eq_ci returns `true` if header `name` contains exactly `text`, ignoring ASCII case.
pub fn (r &Request) header_eq_ci(name string, text string) bool {
	h :: r.header(name)
	return slice_eq_ci(r.buf, h, text)
}

// path_str returns request path as a `string`.
// NOTE: parse buffer memory is borrowed!
pub fn (r &Request) path_str() string {
	return slice_str(r.buf, r.path)
}

// target_str returns request target as a `string`.
// NOTE: parse buffer memory is borrowed!
pub fn (r &Request) target_str() string {
	return slice_str(r.buf, r.target)
}

// path_eq returns `true` if the request path equals `text`.
pub fn (r &Request) path_eq(text string) bool {
	return slice_eq(r.buf, r.path, text)
}

// path_starts_with returns `true` if the request path begins with `text`.
pub fn (r &Request) path_starts_with(text string) bool {
	return slice_starts_with(r.buf, r.path, text)
}

// query_param sets `out` to value of query parameter `name`, or returns `false`.
pub fn (r &Request) query_param(name string, out &Slice) bool {
	return query_value(r.buf, r.query, name, out)
}

// is_ctl returns `true` if `c` is an ASCII control byte != HTAB.
fn is_ctl(c u8) bool {
	return (c < u8(32) && c != u8(9)) || c == u8(127)
}

// parse_u64 returns the decimal value `s` contains in `buf`, or `-1`.
fn parse_u64(buf &u8, s Slice) i64 {
	if s.len == 0 || s.len > 18 {
		return i64(-1)
	}
	v := i64(0)
	for i in 0..s.len {
		c :: buf[s.off + i]
		if !c.is_digit() {
			return i64(-1)
		}
		v = v * i64(10) + i64(int(c - u8(`0`)))
	}
	return v
}

// find_head returns the offset just past the empty line ending a message head in the first `len` bytes of `buf`, or `-1`. Scan starts at `from`.
pub fn find_head(buf &u8, len int, from int) int {
	i := if from > 0 { from } else { 0 }
	for i < len {
		if buf[i] == u8(10) {
			if i + 1 < len && buf[i + 1] == u8(10) {
				return i + 2
			}
			if i + 2 < len && buf[i + 1] == u8(13) && buf[i + 2] == u8(10) {
				return i + 3
			}
		}
		i++
	}
	return -1
}

// resume_offset returns the start of next `find_head` scan of a buffer with `len` bytes.
fn resume_offset(len int) int {
	return if len > 3 { len - 3 } else { 0 }
}

fn line_end(buf &u8, from int, end int) int {
	i := from
	for i < end {
		if buf[i] == u8(10) {
			return i
		}
		i++
	}
	return end
}

// crlf_line_stop returns offset of CR before LF at `eol`, or `-1`.
fn crlf_line_stop(buf &u8, from int, eol int) int {
	if eol <= from || buf[eol - 1] != u8(13) {
		return -1
	}
	return eol - 1
}

fn trim_ws(buf &u8, s Slice) Slice {
	off := s.off
	len := s.len
	for len > 0 && (buf[off] == u8(32) || buf[off] == u8(9)) {
		off++
		len--
	}
	for len > 0 && (buf[off + len - 1] == u8(32) || buf[off + len - 1] == u8(9)) {
		len--
	}
	return Slice{off: off, len: len}
}

fn find_header(buf &u8, fields &HeaderField, count int, name string, from int) int {
	for i in from..count {
		if slice_eq_ci(buf, fields[i].name, name) {
			return i
		}
	}
	return -1
}

fn count_headers(buf &u8, fields &HeaderField, count int, name string) int {
	n := 0
	for i in 0..count {
		if slice_eq_ci(buf, fields[i].name, name) {
			n++
		}
	}
	return n
}

fn has_list_token(buf &u8, fields &HeaderField, count int, name string, token string) bool {
	for i in 0..count {
		if slice_eq_ci(buf, fields[i].name, name) && slice_has_token_ci(buf, fields[i].value, token) {
			return true
		}
	}
	return false
}

// parse_content_length parses `Content-Length` of `count` fields into `out`, `-1` if nothing is left.
fn parse_content_length(buf &u8, fields &HeaderField, count int, out &i64) bool {
	*out = i64(-1)
	i :: find_header(buf, fields, count, 'content-length', 0)
	if i < 0 {
		return true
	}
	if find_header(buf, fields, count, 'content-length', i + 1) >= 0 {
		return false
	}
	v :: parse_u64(buf, fields[i].value)
	if v < i64(0) {
		return false
	}
	*out = v
	return true
}

enum TransferCoding {
	none
	chunked
	chunked_last
	unframed
}

fn transfer_coding_of(buf &u8, fields &HeaderField, count int) TransferCoding {
	has_field := false
	codings := 0
	chunked_count := 0
	is_chunked_last := false
	for i in 0..count {
		if !slice_eq_ci(buf, fields[i].name, 'transfer-encoding') {
			continue
		}
		has_field = true
		value :: fields[i].value
		pos := value.off
		item := Slice{}
		for next_list_item(buf, value, &pos, &item) {
			codings++
			is_chunked_last = slice_eq_ci(buf, item, 'chunked')
			if is_chunked_last {
				chunked_count++
			}
		}
	}
	if !has_field {
		return .none
	}
	if !is_chunked_last || chunked_count != 1 {
		return .unframed
	}
	return if codings == 1 { .chunked } else { .chunked_last }
}

fn parse_version(buf &u8, s Slice, out &Version) bool {
	if slice_eq(buf, s, 'HTTP/1.1') {
		*out = .http_1_1
		return true
	}
	if slice_eq(buf, s, 'HTTP/1.0') {
		*out = .http_1_0
		return true
	}
	return false
}

// version_of returns the `Version` part of `text` like `HTTP/1.1`, or `none`.
pub fn version_of(text string) ?Version {
	v := Version.http_1_1
	if !parse_version(text.str, Slice{off: 0, len: int(text.len)}, &v) {
		return none
	}
	return v
}

// is_http_version returns `true` if `s` is an `HTTP/x.y` version.
fn is_http_version(buf &u8, s Slice) bool {
	if s.len != 8 || !slice_eq(buf, Slice{off: s.off, len: 5}, 'HTTP/') {
		return false
	}
	major :: buf[s.off + 5]
	minor :: buf[s.off + 7]
	return major >= u8(`0`) && major <= u8(`9`) && buf[s.off + 6] == u8(`.`) && minor >= u8(`0`) && minor <= u8(`9`)
}

// parse parses the request head in the first `len` bytes of `buf` into `r`.
// NOTE: calls after `.incomplete` resume the search for the end of the head, `reset` before a new message.
pub fn (r &Request) parse(buf &u8, len int, max_target int) ParseResult {
	if r.scan_from > len {
		r.scan_from = 0
	}
	head_end :: find_head(buf, len, r.scan_from)
	if head_end < 0 {
		r.scan_from = resume_offset(len)
		return .incomplete
	}
	r.reset()
	r.buf = buf
	r.head_len = head_end

	first_eol :: line_end(buf, 0, head_end)
	line_stop :: crlf_line_stop(buf, 0, first_eol)
	if line_stop < 0 {
		return .bad_request
	}
	method_end := -1
	for i in 0..line_stop {
		if buf[i] == u8(32) {
			method_end = i
			break
		}
	}
	if method_end <= 0 {
		return .bad_request
	}
	target_end := -1
	for i in method_end + 1..line_stop {
		if buf[i] == u8(32) {
			target_end = i
			break
		}
	}
	if target_end < 0 || target_end == method_end + 1 {
		return .bad_request
	}
	r.method = parse_method(buf, method_end)
	if r.method == .unknown {
		return .not_implemented
	}
	target_len :: target_end - method_end - 1
	if target_len > max_target {
		return .uri_too_long
	}
	r.target = Slice{off: method_end + 1, len: target_len}
	for i in r.target.off..target_end {
		if is_ctl(buf[i]) || buf[i] == u8(9) {
			return .bad_request
		}
	}

	version := Version.http_1_1
	version_part :: Slice{off: target_end + 1, len: line_stop - target_end - 1}
	if !parse_version(buf, version_part, &version) {
		// 505 is only for a well formed `HTTP/x.y` of another version.
		return if is_http_version(buf, version_part) { .unsupported_version } else { .bad_request }
	}
	r.version = version
	r.keep_alive = version == .http_1_1

	path := Slice{}
	query := Slice{}
	split_target(buf, r.target, &path, &query)
	r.path = path
	r.query = query
	if r.path.len == 0 {
		return .bad_request
	}

	header_result :: parse_header_lines(buf, first_eol + 1, head_end, &r.headers[0], &r.nheaders)
	if header_result != .ok {
		return header_result
	}
	return r.finish_head(buf)
}

fn (r &Request) finish_head(buf &u8) ParseResult {
	fields :: &r.headers[0]
	count :: r.nheaders
	length := i64(-1)
	if !parse_content_length(buf, fields, count, &length) {
		return .bad_request
	}
	coding :: transfer_coding_of(buf, fields, count)
	if coding != .none {
		if length >= i64(0) {
			return .bad_request // refused in RFC 9112 6.1
		}
		if coding == .unframed {
			return .bad_request // RFC 9112 6.3
		}
		if coding == .chunked_last {
			return .not_implemented
		}
		r.chunked = true
	}
	r.content_length = length

	hosts :: count_headers(buf, fields, count, 'host')
	if hosts > 1 || (hosts == 0 && r.version == .http_1_1) {
		return .bad_request // RFC 9112 3.2
	}

	if has_list_token(buf, fields, count, 'connection', 'close') {
		r.keep_alive = false
	} else if has_list_token(buf, fields, count, 'connection', 'keep-alive') {
		r.keep_alive = true
	}

	if r.has_header('expect') {
		if !r.header_eq_ci('expect', '100-continue') {
			return .not_implemented
		}
		r.expect_continue = true
	}

	if !r.chunked && r.method.has_body() && length < i64(0) {
		return .length_required
	}
	return .ok
}

fn parse_header_lines(buf &u8, from int, head_end int, fields &HeaderField, count &int) ParseResult {
	pos := from
	for pos < head_end {
		eol :: line_end(buf, pos, head_end)
		end :: crlf_line_stop(buf, pos, eol)
		if end < 0 {
			return .bad_request // bare LF line end
		}
		if end == pos {
			break // empty line ends head
		}
		if buf[pos] == u8(32) || buf[pos] == u8(9) {
			return .bad_request // continuation line (`obs-fold`), refused by RFC 9112 5.2
		}
		colon := -1
		for i in pos..end {
			if buf[i] == u8(`:`) {
				colon = i
				break
			}
			if !is_tchar(buf[i]) {
				return .bad_request
			}
		}
		if colon <= pos {
			return .bad_request
		}
		for i in colon + 1..end {
			if is_ctl(buf[i]) {
				return .bad_request
			}
		}
		if *count >= c_max_headers {
			return .too_many_headers
		}
		fields[*count] = HeaderField{
			name:  Slice{off: pos, len: colon - pos}
			value: trim_ws(buf, Slice{off: colon + 1, len: end - colon - 1})
		}
		*count = *count + 1
		pos = eol + 1
	}
	return .ok
}

// NOTE: `Slice` / `buf` is memory the request borrows!
pub struct ResponseHead {
	buf            &u8
	version        Version
	code           int
	reason         Slice
	head_len       int
	content_length i64
	chunked        bool
	keep_alive     bool
	scan_from      int
	nheaders       int
	headers        [c_max_headers]HeaderField
}

// reset resets `h` for the next response.
pub fn (h &ResponseHead) reset() {
	h.buf = nil
	h.version = .http_1_1
	h.code = 0
	h.reason = Slice{}
	h.head_len = 0
	h.content_length = i64(-1)
	h.chunked = false
	h.keep_alive = true
	h.scan_from = 0
	h.nheaders = 0
}

// header_name returns the name of header at index `i`.
pub fn (h &ResponseHead) header_name(i int) Slice {
	return h.headers[i].name
}

// header_value returns the value of header at index `i`.
pub fn (h &ResponseHead) header_value(i int) Slice {
	return h.headers[i].value
}

// header returns value of the first header `name`, ignoring ASCII case, or an empty slice.
pub fn (h &ResponseHead) header(name string) Slice {
	i :: find_header(h.buf, &h.headers[0], h.nheaders, name, 0)
	if i < 0 {
		return Slice{}
	}
	return h.headers[i].value
}

// has_header returns `true` if `name` is present, also if mathing an empty value.
pub fn (h &ResponseHead) has_header(name string) bool {
	return find_header(h.buf, &h.headers[0], h.nheaders, name, 0) >= 0
}

// header_eq_ci returns `true` if header `name` contains exactly `text`, ignoring ASCII case.
pub fn (h &ResponseHead) header_eq_ci(name string, text string) bool {
	return slice_eq_ci(h.buf, h.header(name), text)
}

// is_informational returns `true` for a `1xx` interim response other than `101`, a final response follows it.
pub fn (h &ResponseHead) is_informational() bool {
	return h.code >= 100 && h.code < 200 && h.code != 101
}

// has_body returns `true` if a body follows the head.
pub fn (h &ResponseHead) has_body() bool {
	return h.chunked || h.content_length != i64(0)
}

// is_body_until_close returns `true` if the body has no frames and ends with the connection.
pub fn (h &ResponseHead) is_body_until_close() bool {
	return !h.chunked && h.content_length < i64(0)
}

// parse parses the response head in the first `len` bytes of `buf` into `h`, with no body if `is_head_request`.
// NOTE: calls after `.incomplete` resume the search for the end of the head. Call `reset` before a new message.
pub fn (h &ResponseHead) parse(buf &u8, len int, is_head_request bool) ParseResult {
	if h.scan_from > len {
		h.scan_from = 0
	}
	head_end :: find_head(buf, len, h.scan_from)
	if head_end < 0 {
		h.scan_from = resume_offset(len)
		return .incomplete
	}
	h.reset()
	h.buf = buf
	h.head_len = head_end

	// status line is version SP 3DIGIT SP [reason] CRLF
	first_eol :: line_end(buf, 0, head_end)
	line_stop :: crlf_line_stop(buf, 0, first_eol)
	if line_stop < 0 {
		return .bad_request
	}
	version_end := -1
	for i in 0..line_stop {
		if buf[i] == u8(32) {
			version_end = i
			break
		}
	}
	if version_end <= 0 {
		return .bad_request
	}
	version := Version.http_1_1
	if !parse_version(buf, Slice{off: 0, len: version_end}, &version) {
		return .unsupported_version
	}
	h.version = version
	h.keep_alive = version == .http_1_1
	code_end :: version_end + 4
	if code_end > line_stop || (code_end < line_stop && buf[code_end] != u8(32)) {
		return .bad_request
	}
	code := 0
	for i in version_end + 1..code_end {
		c :: buf[i]
		if !c.is_digit() {
			return .bad_request
		}
		code = code * 10 + int(c - u8(`0`))
	}
	if code < 100 || code > 599 {
		return .bad_request
	}
	h.code = code
	reason_start :: if code_end < line_stop { code_end + 1 } else { line_stop }
	h.reason = Slice{off: reason_start, len: line_stop - reason_start}

	header_result :: parse_header_lines(buf, first_eol + 1, head_end, &h.headers[0], &h.nheaders)
	if header_result != .ok {
		return header_result
	}
	return h.finish_head(buf, is_head_request)
}

fn (h &ResponseHead) finish_head(buf &u8, is_head_request bool) ParseResult {
	fields :: &h.headers[0]
	count :: h.nheaders
	length := i64(-1)
	if !parse_content_length(buf, fields, count, &length) {
		return .bad_request
	}
	if has_list_token(buf, fields, count, 'connection', 'close') {
		h.keep_alive = false
	} else if has_list_token(buf, fields, count, 'connection', 'keep-alive') {
		h.keep_alive = true
	}
	// RFC 9112 6.3 `Transfer-Encoding` overrides `Content-Length`
	coding :: transfer_coding_of(buf, fields, count)
	if coding != .none {
		if length >= i64(0) {
			h.keep_alive = false // both frames at once, connection is not reused
		}
		length = i64(-1)
		h.chunked = coding != .unframed
	}
	h.content_length = length
	if is_head_request || h.code < 200 || h.code == 204 || h.code == 304 {
		h.content_length = i64(0)
		h.chunked = false
	}
	if h.is_body_until_close() {
		h.keep_alive = false
	}
	return .ok
}
