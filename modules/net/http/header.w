// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

c_common_header_names :: [
	// field names of `CommonHeader`, in enum order
	'Accept',
	'Accept-CH',
	'Accept-Charset',
	'Accept-CH-Lifetime',
	'Accept-Encoding',
	'Accept-Language',
	'Accept-Patch',
	'Accept-Post',
	'Accept-Ranges',
	'Access-Control-Allow-Credentials',
	'Access-Control-Allow-Headers',
	'Access-Control-Allow-Methods',
	'Access-Control-Allow-Origin',
	'Access-Control-Expose-Headers',
	'Access-Control-Max-Age',
	'Access-Control-Request-Headers',
	'Access-Control-Request-Method',
	'Age',
	'Allow',
	'Alt-Svc',
	'Authorization',
	'Authority',
	'Cache-Control',
	'Clear-Site-Data',
	'Connection',
	'Content-Disposition',
	'Content-Encoding',
	'Content-Language',
	'Content-Length',
	'Content-Location',
	'Content-Range',
	'Content-Security-Policy',
	'Content-Security-Policy-Report-Only',
	'Content-Type',
	'Cookie',
	'Cross-Origin-Embedder-Policy',
	'Cross-Origin-Opener-Policy',
	'Cross-Origin-Resource-Policy',
	'Date',
	'Device-Memory',
	'Digest',
	'DNT',
	'Early-Data',
	'ETag',
	'Expect',
	'Expect-CT',
	'Expires',
	'Feature-Policy',
	'Forwarded',
	'From',
	'Host',
	'If-Match',
	'If-Modified-Since',
	'If-None-Match',
	'If-Range',
	'If-Unmodified-Since',
	'Index',
	'Keep-Alive',
	'Large-Allocation',
	'Last-Modified',
	'Link',
	'Location',
	'NEL',
	'Origin',
	'Pragma',
	'Proxy-Authenticate',
	'Proxy-Authorization',
	'Range',
	'Referer',
	'Referrer-Policy',
	'Retry-After',
	'Save-Data',
	'Sec-Fetch-Dest',
	'Sec-Fetch-Mode',
	'Sec-Fetch-Site',
	'Sec-Fetch-User',
	'Sec-WebSocket-Accept',
	'Sec-WebSocket-Key',
	'Server',
	'Server-Timing',
	'Set-Cookie',
	'SourceMap',
	'Strict-Transport-Security',
	'TE',
	'Timing-Allow-Origin',
	'Tk',
	'Trailer',
	'Transfer-Encoding',
	'Upgrade',
	'Upgrade-Insecure-Requests',
	'User-Agent',
	'Vary',
	'Via',
	'Want-Digest',
	'Warning',
	'WWW-Authenticate',
	'X-Content-Type-Options',
	'X-DNS-Prefetch-Control',
	'X-Forwarded-For',
	'X-Forwarded-Host',
	'X-Forwarded-Proto',
	'X-Frame-Options',
	'X-XSS-Protection',
]

pub enum CommonHeader {
	accept
	accept_ch
	accept_charset
	accept_ch_lifetime
	accept_encoding
	accept_language
	accept_patch
	accept_post
	accept_ranges
	access_control_allow_credentials
	access_control_allow_headers
	access_control_allow_methods
	access_control_allow_origin
	access_control_expose_headers
	access_control_max_age
	access_control_request_headers
	access_control_request_method
	age
	allow
	alt_svc
	authorization
	authority
	cache_control
	clear_site_data
	connection
	content_disposition
	content_encoding
	content_language
	content_length
	content_location
	content_range
	content_security_policy
	content_security_policy_report_only
	content_type
	cookie
	cross_origin_embedder_policy
	cross_origin_opener_policy
	cross_origin_resource_policy
	date
	device_memory
	digest
	dnt
	early_data
	etag
	expect
	expect_ct
	expires
	feature_policy
	forwarded
	from
	host
	if_match
	if_modified_since
	if_none_match
	if_range
	if_unmodified_since
	index
	keep_alive
	large_allocation
	last_modified
	link
	location
	nel
	origin
	pragma
	proxy_authenticate
	proxy_authorization
	range
	referer
	referrer_policy
	retry_after
	save_data
	sec_fetch_dest
	sec_fetch_mode
	sec_fetch_site
	sec_fetch_user
	sec_websocket_accept
	sec_websocket_key
	server
	server_timing
	set_cookie
	sourcemap
	strict_transport_security
	te
	timing_allow_origin
	tk
	trailer
	transfer_encoding
	upgrade
	upgrade_insecure_requests
	user_agent
	vary
	via
	want_digest
	warning
	www_authenticate
	x_content_type_options
	x_dns_prefetch_control
	x_forwarded_for
	x_forwarded_host
	x_forwarded_proto
	x_frame_options
	x_xss_protection
}

// name returns the field name of `h`.
pub fn (h CommonHeader) name() string {
	return c_common_header_names[int(h)]
}

// common_header_of returns `CommonHeader` with field name `name`, ignoring ASCII case, or `none`.
pub fn common_header_of(name string) ?CommonHeader {
	for i in 0..c_common_header_names.len {
		if str_eq_ci(c_common_header_names[i], name) {
			return CommonHeader(i)
		}
	}
	return none
}

struct HeaderKV {
	key   string
	value string
}

pub struct Header {
	fields    []HeaderKV
	allocator mem.Allocator
}

pub struct HeaderConfig {
	key   CommonHeader
	value string
}

@[params]
pub struct HeaderQueryConfig {
	exact bool // match key exact - no case ignoring
	a     mem.Allocator // allocator of returned array
}

@[params]
pub struct HeaderRenderConfig {
	title_case bool
	lower_case bool
	a          mem.Allocator // allocator of returned `string`
}

// make_header returns `Header` with fields of `kvs`, allocated via `a`.
pub fn make_header(kvs ...HeaderConfig, a mem.Allocator) Header {
	alloc :: __pick_allocator(a, context.@allocator)
	h := Header{
		fields:    []HeaderKV{cap: kvs.len, @allocator: alloc}
		allocator: alloc
	}
	for kv in kvs {
		h.add(kv.key, kv.value)
	}
	return h
}

// make_header_from_map returns `Header` with fields of `kvs`, allocated via `a`.
pub fn make_header_from_map(kvs #[CommonHeader]string, a mem.Allocator) Header {
	h := make_header(a)
	h.add_map(kvs)
	return h
}

// make_custom_header_from_map returns `Header` with fields of `kvs`, allocated via `a`.
pub fn make_custom_header_from_map(kvs #[string]string, a mem.Allocator) !Header {
	h := make_header(a)
	h.add_custom_map(kvs) or {
		h.free()
		return err
	}
	return h
}

// free frees the fields of `h`.
pub fn (h &Header) free() {
	for kv in h.fields {
		h.allocator.free(kv.key.str)
		h.allocator.free(kv.value.str)
	}
	h.fields.free()
}

// add_field appends a copy of `key` and `value`.
fn (h &Header) add_field(key string, value string) {
	h.fields << HeaderKV{
		key:   key.clone(h.allocator)
		value: value.clone(h.allocator)
	}
}

fn (h &Header) remove_at(i int) {
	kv :: h.fields[i]
	h.allocator.free(kv.key.str)
	h.allocator.free(kv.value.str)
	h.fields.delete(i)
}

// add appends a field with key `key`.
pub fn (h &Header) add(key CommonHeader, value string) {
	h.add_field(key.name(), value)
}

// add_custom appends a field with key `key`.
pub fn (h &Header) add_custom(key string, value string) ! {
	check_header_key(key)!
	h.add_field(key, value)
}

// add_map appends the fields of `kvs`.
pub fn (h &Header) add_map(kvs #[CommonHeader]string) {
	for key, value in kvs {
		h.add(key, value)
	}
}

// add_custom_map appends the fields of `kvs`.
pub fn (h &Header) add_custom_map(kvs #[string]string) ! {
	for key, value in kvs {
		h.add_custom(key, value)!
	}
}

// set sets (replaces!) values of all fields `key` by field with `value`.
pub fn (h &Header) set(key CommonHeader, value string) {
	h.set_field(key.name(), value)
}

// set_custom replaces the values of all fields with `key`, ignoring ASCII case, by one field with `value`.
pub fn (h &Header) set_custom(key string, value string) ! {
	check_header_key(key)!
	h.set_field(key, value)
}

// set_field replaces the first field with `key` in place and removes the others.
fn (h &Header) set_field(key string, value string) {
	at := -1
	i := 0
	for i < h.fields.len {
		if !str_eq_ci(h.fields[i].key, key) {
			i++
			continue
		}
		if at >= 0 {
			h.remove_at(i)
			continue
		}
		at = i
		i++
	}
	if at < 0 {
		h.add_field(key, value)
		return
	}
	old :: h.fields[at]
	h.allocator.free(old.key.str)
	h.allocator.free(old.value.str)
	h.fields[at] = HeaderKV{
		key:   key.clone(h.allocator)
		value: value.clone(h.allocator)
	}
}

// delete removes all fields with `key`.
pub fn (h &Header) delete(key CommonHeader) {
	h.delete_custom(key.name())
}

// delete_custom removes all fields with `key`, ignoring ASCII case.
pub fn (h &Header) delete_custom(key string) {
	i := 0
	for i < h.fields.len {
		if str_eq_ci(h.fields[i].key, key) {
			h.remove_at(i)
		} else {
			i++
		}
	}
}

fn (h &Header) index_of(key string, exact bool) int {
	for i in 0..h.fields.len {
		field_key :: h.fields[i].key
		if (exact && field_key == key) || (!exact && str_eq_ci(field_key, key)) {
			return i
		}
	}
	return -1
}

// contains returns `true` if `h` has a field with `key`.
pub fn (h &Header) contains(key CommonHeader) bool {
	return h.index_of(key.name(), false) >= 0
}

// contains_custom returns `true` if `h` has a field with `key`.
pub fn (h &Header) contains_custom(key string, flags HeaderQueryConfig) bool {
	return h.index_of(key, flags.exact) >= 0
}

// get returns the value of first field with `key`, or `none`.
// NOTE: the result borrows the memory of `h`.
pub fn (h &Header) get(key CommonHeader) ?string {
	return h.get_custom(key.name())
}

// get_custom returns value of first field with `key`, or `none`.
// NOTE: the result borrows the memory of `h`.
pub fn (h &Header) get_custom(key string, flags HeaderQueryConfig) ?string {
	i :: h.index_of(key, flags.exact)
	if i < 0 {
		return none
	}
	return h.fields[i].value
}

// starting_with returns key of first field whose key starts with `prefix`, `none` otherwise.
// NOTE: the result borrows the memory of `h`.
pub fn (h &Header) starting_with(prefix string) ?string {
	for kv in h.fields {
		if kv.key.starts_with(prefix) {
			return kv.key
		}
	}
	return none
}

// values returns values of all fields with `key` in new array allocated via `a`.
// NOTE: the values borrow the memory of `h`.
pub fn (h &Header) values(key CommonHeader, a mem.Allocator) []string {
	return h.custom_values(key.name(), a: a)
}

// custom_values returns values of all fields with `key` in new array allocated via `flags.a`.
// NOTE: the values borrow the memory of `h`.
pub fn (h &Header) custom_values(key string, flags HeaderQueryConfig) []string {
	alloc :: __pick_allocator(flags.a, context.@allocator)
	out := []string{cap: 2, @allocator: alloc}
	for kv in h.fields {
		if (flags.exact && kv.key == key) || (!flags.exact && str_eq_ci(kv.key, key)) {
			out << kv.value
		}
	}
	return out
}

// keys returns all distinct keys of `h` in the order they were added, in a new array allocated via `a`.
// NOTE: the keys borrow the memory of `h`.
pub fn (h &Header) keys(a mem.Allocator) []string {
	alloc :: __pick_allocator(a, context.@allocator)
	out := []string{cap: h.fields.len, @allocator: alloc}
	for kv in h.fields {
		if kv.key !in out {
			out << kv.key
		}
	}
	return out
}

// render returns all fields as header lines ending in CRLF, allocated via `flags.a`.
pub fn (h &Header) render(flags HeaderRenderConfig) string {
	alloc :: __pick_allocator(flags.a, context.@allocator)
	b := strings.new_builder(h.fields.len * 48, alloc)
	h.render_into(b, flags)
	out :: b.clone(alloc)
	b.free()
	return out
}

// render_into writes all fields to `b` as header lines ending in CRLF.
pub fn (h &Header) render_into(b strings.Builder, flags HeaderRenderConfig) {
	for kv in h.fields {
		if flags.lower_case {
			for i in 0..int(kv.key.len) {
				b.write_u8(kv.key.at(i).to_lower())
			}
		} else if flags.title_case {
			write_title_case_key(b, kv.key)
		} else {
			b.write_string(kv.key)
		}
		b.write_string(': ')
		b.write_string(kv.value)
		b.write_string('\r\n')
	}
}

// write_title_case_key writes the `CommonHeader` name of `key`, or `key` with only its first letter and those after a `-` in upper case.
fn write_title_case_key(b strings.Builder, key string) {
	if common := common_header_of(key) {
		b.write_string(common.name())
		return
	}
	is_word_start := true
	for i in 0..int(key.len) {
		c :: key.at(i)
		if is_word_start && c >= u8(`a`) && c <= u8(`z`) {
			b.write_u8(c - u8(32))
		} else if is_word_start {
			b.write_u8(c)
		} else {
			b.write_u8(c.to_lower())
		}
		is_word_start = c == u8(`-`)
	}
}

// join returns a new `Header` with the fields of `h` followed by those of `other`, allocated via `a`.
pub fn (h &Header) join(other &Header, a mem.Allocator) Header {
	out := make_header(a)
	for kv in h.fields {
		out.add_field(kv.key, kv.value)
	}
	for kv in other.fields {
		out.add_field(kv.key, kv.value)
	}
	return out
}

// str returns all fields as header lines ending in CRLF, allocated via `a`.
pub fn (h &Header) str(a mem.Allocator) string {
	return h.render(a: a)
}

// to_header returns the header fields of `r` as a `Header`, allocated via `a`.
pub fn (r &Request) to_header(a mem.Allocator) Header {
	h := make_header(a)
	for i in 0..r.nheaders {
		h.add_field(slice_str(r.buf, r.headers[i].name), slice_str(r.buf, r.headers[i].value))
	}
	return h
}

// to_header returns the header fields of `h` as a `Header`, allocated via `a`.
pub fn (h &ResponseHead) to_header(a mem.Allocator) Header {
	out := make_header(a)
	for i in 0..h.nheaders {
		out.add_field(slice_str(h.buf, h.headers[i].name), slice_str(h.buf, h.headers[i].value))
	}
	return out
}

// check_header_key checks that `key` is a non empty RFC 9110 token.
fn check_header_key(key string) ! {
	if key.len == 0 {
		return error('net.http: empty header key'@error, code: 2)
	}
	for i in 0..int(key.len) {
		if !is_tchar(key.at(i)) {
			return error("net.http: invalid header key: '${key}'"@error, code: 1)
		}
	}
}

fn str_eq_ci(left string, right string) bool {
	if left.len != right.len {
		return false
	}
	for i in 0..int(left.len) {
		if left.at(i).to_lower() != right.at(i).to_lower() {
			return false
		}
	}
	return true
}
