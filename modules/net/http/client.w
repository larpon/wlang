// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import net
$import strings
$import net.urllib

c_redirects_max :: 10
c_client_read_chunk :: 16384
c_default_http_port :: 80

@[params]
pub struct FetchConfig {
	url            string
	method         Method = .get
	header         Header // extra header fields sent as-is
	data           string // request body
	params         #[string]string // query parameters
	cookies        #[string]string // sent via `Cookie` header
	user_agent     string = 'w.http'
	allow_redirect bool = true
	timeout_ms     int = 30000 // limit of connect and each wait for the server
	a              mem.Allocator // allocator of `Response`
}

pub struct Response {
	status_code int
	version     Version
	header      Header
	body        string
	allocator   mem.Allocator
}

// free frees the memory of `r`.
pub fn (r &Response) free() {
	r.header.free()
	if r.body.str != nil {
		r.allocator.free(r.body.str)
	}
	r.body = string{}
}

// status returns the `Status` of `r`, or `none`.
pub fn (r &Response) status() ?Status {
	return status_of(r.status_code)
}

// cookies returns response cookies.
pub fn (r &Response) cookies(a mem.Allocator) []Cookie {
	return read_set_cookies(&r.header, a)
}

// get sends a `FETCH` request for `cfg.url`.
pub fn fetch(cfg FetchConfig) !Response {
	alloc :: __pick_allocator(cfg.a, context.@allocator)
	url := urllib.parse(cfg.url, alloc)!
	if cfg.params.len > 0 {
		add_query_params(&url, cfg.params, alloc)
	}
	method := cfg.method
	data := cfg.data
	for redirect := 0; true; redirect++ {
		res := send_request(&url, method, data, cfg) or {
			url.free()
			return err
		}
		code :: res.status_code
		is_redirect :: code == 301 || code == 302 || code == 303 || code == 307 || code == 308
		if !cfg.allow_redirect || !is_redirect {
			url.free()
			return res
		}
		if redirect == c_redirects_max {
			res.free()
			url.free()
			return error('net.http: more than ${c_redirects_max} redirects for `${cfg.url}`'@error)
		}
		location :: res.header.get(.location) or {
			url.free()
			return res
		}
		next := url.parse(location, alloc) or {
			url.free()
			return res
		}
		res.free()
		url.free()
		url = next
		if code == 303 || ((code == 301 || code == 302) && method == .post) {
			method = .get
			data = ''
		}
	}
	url.free()
	return error('net.http: no response for `${cfg.url}`'@error)
}

fn add_query_params(url &urllib.URL, params #[string]string, a mem.Allocator) {
	encoded :: url_encode_form_data(params, a)
	if url.raw_query.len == 0 {
		url.raw_query = encoded
		return
	}
	query :: '${url.raw_query}&${encoded}'@(a)
	a.free(url.raw_query.str)
	a.free(encoded.str)
	url.raw_query = query
}

fn send_request(url &urllib.URL, method Method, data string, cfg FetchConfig) !Response {
	a :: __pick_allocator(cfg.a, context.@allocator)
	if url.scheme != 'http' {
		return error('net.http: `${url.scheme}` URLs are not supported, only `http` (`net` has no TLS)'@error)
	}
	host := url.hostname(a)
	defer {
		a.free(host.str)
	}
	port_text := url.port(a)
	defer {
		a.free(port_text.str)
	}
	port := if port_text.len == 0 { c_default_http_port } else { port_text.int() }
	if port <= 0 || port > 65535 {
		return error('net.http: invalid port in `${url.host}`'@error)
	}
	addr :: net.resolve(host, u16(port))!
	sock := net.tcp_connect_timeout(addr, cfg.timeout_ms)!
	defer {
		sock.close()
	}
	net.set_nonblocking(sock.fd)!
	net.set_no_sigpipe(sock.fd)!
	poller := net.make_poller(1, a)
	defer {
		poller.free()
	}
	poller.add(sock.fd, net.c_pollout, u64(0))

	out := strings.new_builder(512 + int(data.len), a)
	defer {
		out.free()
	}
	write_request(out, url, method, data, cfg)
	sent := 0
	for sent < out.len {
		wait_ready(&poller, cfg.timeout_ms)!
		st := net.IOResult.ok
		sent += net.write_nonblocking(sock.fd, &u8(out.data) + sent, out.len - sent, &st)
		if st == .failed || st == .eof {
			return error('net.http: sending the request to `${url.host}` failed'@error)
		}
	}
	poller.set_events(0, net.c_pollin)
	return read_response(sock.fd, &poller, method == .head, cfg.timeout_ms, a)
}

fn write_request(b strings.Builder, url &urllib.URL, method Method, data string, cfg FetchConfig) {
	a :: __pick_allocator(cfg.a, context.@allocator)
	uri := url.request_uri(a)
	b.write_string(method.name())
	b.write_u8(u8(` `))
	b.write_string(uri)
	b.write_string(' HTTP/1.1\r\n')
	a.free(uri.str)
	add_header(b, 'Host', url.host)
	if !cfg.header.contains(.user_agent) && cfg.user_agent.len > 0 {
		add_header(b, 'User-Agent', cfg.user_agent)
	}
	if cfg.cookies.len > 0 {
		b.write_string('Cookie: ')
		n := 0
		for name, value in cfg.cookies {
			if n > 0 {
				b.write_string('; ')
			}
			b.write_string(name)
			b.write_u8(u8(`=`))
			b.write_string(value)
			n++
		}
		b.write_string('\r\n')
	}
	if data.len > 0 || method.has_body() {
		add_header_i64(b, 'Content-Length', i64(data.len))
	}
	add_header(b, 'Connection', 'close')
	cfg.header.render_into(b)
	end_head(b)
	b.write_string(data)
}

// wait_ready waits until `poller` is ready, or errors after `timeout_ms`.
fn wait_ready(poller &net.Poller, timeout_ms int) ! {
	ready :: poller.wait(timeout_ms)!
	if ready == 0 {
		return error('net.http: no answer within ${timeout_ms} ms'@error)
	}
}

fn read_response(fd int, poller &net.Poller, is_head_request bool, timeout_ms int, a mem.Allocator) !Response {
	buf := strings.new_builder(c_client_read_chunk, a)
	defer {
		buf.free()
	}
	response_head := ResponseHead{}
	response_head.reset()
	has_head := false
	chunks := ChunkedScanner{}
	scanned := 0 // body bytes fed to `chunks`
	for {
		if has_head && is_body_complete(&response_head, &chunks, buf.len) {
			break
		}
		if !buf.reserve(c_client_read_chunk) {
			return error('net.http: out of memory reading the response'@error)
		}
		wait_ready(poller, timeout_ms)!
		st := net.IOResult.ok
		got :: net.read_nonblocking(fd, &u8(buf.data) + buf.len, buf.cap - buf.len, &st)
		if st == .eof {
			if has_head && response_head.is_body_until_close() {
				break
			}
			return error('net.http: the connection closed before the response was complete'@error)
		}
		if st == .failed {
			return error('net.http: reading the response failed'@error)
		}
		buf.len += got
		for !has_head {
			res :: response_head.parse(&u8(buf.data), buf.len, is_head_request)
			if res == .incomplete {
				break
			}
			if res != .ok {
				return error('net.http: malformed response (${res})'@error)
			}
			if !response_head.is_informational() {
				has_head = true
				break
			}
			// a `1xx` interim response precedes the final one
			left :: buf.len - response_head.head_len
			mem.memmove(buf.data, &u8(buf.data) + response_head.head_len, isize(left))
			buf.len = left
			response_head.reset()
		}
		if has_head && response_head.chunked {
			fed :: chunks.feed(&u8(buf.data) + response_head.head_len + scanned, buf.len - response_head.head_len - scanned)
			scanned += fed
			if chunks.has_failed() {
				return error('net.http: malformed chunked response body'@error)
			}
		}
	}
	body_at :: &u8(buf.data) + response_head.head_len
	body_len := buf.len - response_head.head_len
	if response_head.chunked {
		body_len = decode_chunked(body_at, body_len)
	} else if response_head.content_length >= i64(0) {
		body_len = int(response_head.content_length)
	}
	return Response{
		status_code: response_head.code
		version:     response_head.version
		header:      response_head.to_header(a)
		body:        slice_clone(body_at, Slice{off: 0, len: body_len}, a)
		allocator:   a
	}
}

// is_body_complete returns `true` when body part of the response is complete.
fn is_body_complete(response_head &ResponseHead, chunks &ChunkedScanner, len int) bool {
	if response_head.chunked {
		return chunks.is_done()
	}
	if response_head.content_length >= i64(0) {
		return i64(len - response_head.head_len) >= response_head.content_length
	}
	return false
}

// get sends a `GET` request for `url`.
pub fn get(url string, a mem.Allocator) !Response {
	return fetch(url: url, a: a)
}

// head sends a `HEAD` request for `url`.
pub fn head(url string, a mem.Allocator) !Response {
	return fetch(url: url, method: .head, a: a)
}

// delete sends a `DELETE` request for `url`.
pub fn delete(url string, a mem.Allocator) !Response {
	return fetch(url: url, method: .delete, a: a)
}

// post sends `data` as plain text to `url` in a `POST` request.
pub fn post(url string, data string, a mem.Allocator) !Response {
	return fetch_with_type(url, .post, data, 'text/plain', a)
}

// post_json sends JSON `data` to `url` in a `POST` request.
pub fn post_json(url string, data string, a mem.Allocator) !Response {
	return fetch_with_type(url, .post, data, 'application/json', a)
}

// post_form sends `data` as a URL encoded form to `url` in a `POST` request.
pub fn post_form(url string, data #[string]string, a mem.Allocator) !Response {
	alloc :: __pick_allocator(a, context.@allocator)
	body :: url_encode_form_data(data, alloc)
	defer {
		alloc.free(body.str)
	}
	return fetch_with_type(url, .post, body, 'application/x-www-form-urlencoded', alloc)
}

// put sends `data` as plain text to `url` in a `PUT` request.
pub fn put(url string, data string, a mem.Allocator) !Response {
	return fetch_with_type(url, .put, data, 'text/plain', a)
}

// patch sends `data` as plain text to `url` in a `PATCH` request.
pub fn patch(url string, data string, a mem.Allocator) !Response {
	return fetch_with_type(url, .patch, data, 'text/plain', a)
}

// get_text returns the body of the response to a `GET` request for `url`, or an empty string if the request failed.
// Returned string is allocated via `a`.
pub fn get_text(url string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	res := get(url, alloc) or { return '' }
	body :: res.body
	res.body = string{}
	res.free()
	return body
}

fn fetch_with_type(url string, method Method, data string, content_type string, a mem.Allocator) !Response {
	alloc :: __pick_allocator(a, context.@allocator)
	header := make_header(alloc)
	defer {
		header.free()
	}
	header.add(.content_type, content_type)
	return fetch(url: url, method: method, header: header, data: data, a: alloc)
}
