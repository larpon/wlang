$import mem
$import mem.leak
$import strings
$import net.http
$import net.http.mime

fn parse_of(text string, r &http.Request) http.ParseResult {
	r.reset()
	return r.parse(text.str, int(text.len), 8000)
}

fn response_of(text string, h &http.ResponseHead) http.ParseResult {
	h.reset()
	return h.parse(text.str, int(text.len), false)
}

fn test_request_line() {
	r := http.Request{}
	req :: 'GET /a/b?x=1&y=2 HTTP/1.1\r\nHost: example.com\r\n\r\n'
	assert parse_of(req, &r) == .ok
	assert r.method == .get
	assert r.path_eq('/a/b')
	assert http.slice_eq(r.buf, r.query, 'x=1&y=2')
	assert r.version == .http_1_1
	assert r.keep_alive
	assert r.nheaders == 1
	assert r.content_length == i64(-1)
	assert r.head_len == int(req.len)

	v := http.Slice{}
	assert r.query_param('y', &v)
	assert http.slice_eq(r.buf, v, '2')
	assert !r.query_param('z', &v)
}

fn test_headers() {
	r := http.Request{}
	req :: 'POST /submit HTTP/1.1\r\nHost: h\r\nContent-Length: 5\r\nX-Case:   spaced\t\r\n\r\nhello'
	assert parse_of(req, &r) == .ok
	assert r.method == .post
	assert r.content_length == i64(5)
	assert r.header_eq_ci('x-case', 'spaced')
	assert r.header_eq_ci('CONTENT-LENGTH', '5')
	assert !r.has_header('nope')
	assert http.slice_eq(r.buf, r.header('host'), 'h')

	empty :: 'GET / HTTP/1.1\r\nHost: h\r\nX-Empty:\r\n\r\n'
	assert parse_of(empty, &r) == .ok
	assert r.has_header('x-empty')
	assert r.header('x-empty').len == 0
}

fn test_incomplete_and_bad() {
	r := http.Request{}
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\n', &r) == .incomplete
	assert parse_of('GET / HTTP/1.1\r\n\r\n', &r) == .bad_request // no Host
	assert parse_of('GET / HTTP/2.0\r\nHost: h\r\n\r\n', &r) == .unsupported_version

	assert parse_of('GET /a b HTTP/1.1\r\nHost: h\r\n\r\n', &r) == .bad_request
	assert parse_of('GET / HTTP/1.1x\r\nHost: h\r\n\r\n', &r) == .bad_request
	assert parse_of('BREW / HTTP/1.1\r\nHost: h\r\n\r\n', &r) == .not_implemented
	assert parse_of('GET /\r\nHost: h\r\n\r\n', &r) == .bad_request
	assert parse_of('POST / HTTP/1.1\r\nHost: h\r\n\r\n', &r) == .length_required

	two_lengths :: 'POST / HTTP/1.1\r\nHost: h\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\n'
	assert parse_of(two_lengths, &r) == .bad_request

	assert parse_of('GET / HTTP/1.1\r\nHost : h\r\n\r\n', &r) == .bad_request

	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\n  more\r\n\r\n', &r) == .bad_request
	assert parse_of('POST / HTTP/1.1\r\nHost: h\r\nTransfer-Encoding: chunked\r\n\r\n', &r) == .ok
	assert r.chunked && r.content_length == i64(-1)
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\nTransfer-Encoding: gzip, chunked\r\n\r\n', &r) == .not_implemented
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\nTransfer-Encoding: xchunked\r\n\r\n', &r) == .bad_request
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\nTransfer-Encoding: chunked, gzip\r\n\r\n', &r) == .bad_request
	te_and_cl :: 'POST / HTTP/1.1\r\nHost: h\r\nTransfer-Encoding: chunked\r\nContent-Length: 3\r\n\r\n'
	assert parse_of(te_and_cl, &r) == .bad_request
	same_lengths :: 'POST / HTTP/1.1\r\nHost: h\r\nContent-Length: 1\r\nContent-Length: 1\r\n\r\n'
	assert parse_of(same_lengths, &r) == .bad_request

	assert parse_of('GET / HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n', &r) == .bad_request
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\nContent Length: 1\r\n\r\n', &r) == .bad_request
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\nX(y): 1\r\n\r\n', &r) == .bad_request
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\nX: a\rb\r\n\r\n', &r) == .bad_request
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\nX: a\x00b\r\n\r\n', &r) == .bad_request
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\nX: a\tb\r\n\r\n', &r) == .ok
	assert parse_of('GET /a\x01b HTTP/1.1\r\nHost: h\r\n\r\n', &r) == .bad_request
	assert parse_of('GET /a\x7fb HTTP/1.1\r\nHost: h\r\n\r\n', &r) == .bad_request
	// bare LF line ends
	assert parse_of('GET / HTTP/1.1\nHost: h\n\n', &r) == .bad_request
	assert parse_of('GET / HTTP/1.1\r\nHost: h\n\r\n', &r) == .bad_request
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\n\n', &r) == .bad_request
}

fn test_parse_resumes() {
	r := http.Request{}
	req :: 'GET / HTTP/1.1\r\nHost: h\r\n\r\n'
	for cut in 1..int(req.len) {
		assert r.parse(req.str, cut, 8000) == .incomplete
	}
	assert r.parse(req.str, int(req.len), 8000) == .ok
	assert r.head_len == int(req.len)
	assert r.scan_from == 0
}

fn test_http_1_0() {
	r := http.Request{}
	assert parse_of('GET / HTTP/1.0\r\n\r\n', &r) == .ok
	assert !r.keep_alive
	assert parse_of('GET / HTTP/1.0\r\nConnection: keep-alive\r\n\r\n', &r) == .ok
	assert r.keep_alive
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\nConnection: close\r\n\r\n', &r) == .ok
	assert !r.keep_alive
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\nConnection: closed\r\n\r\n', &r) == .ok
	assert r.keep_alive
	assert parse_of('GET / HTTP/1.1\r\nHost: h\r\nConnection: Upgrade, CLOSE\r\n\r\n', &r) == .ok
	assert !r.keep_alive
	assert parse_of('GET / HTTP/1.0\r\nConnection: keep-alives\r\n\r\n', &r) == .ok
	assert !r.keep_alive
}

fn decoded(path string, out &u8) int {
	s :: http.Slice{off: 0, len: int(path.len)}
	return http.decode_path(path.str, s, out, 256)
}

fn test_decode_path() {
	out := []u8{len: 256}
	n := decoded('/a%20b/c.txt', out.data)
	assert n == 10
	assert http.raw_str(out.data, n) == '/a b/c.txt'

	assert decoded('/../etc/passwd', out.data) == -1
	assert decoded('/a/../b', out.data) == -1
	assert decoded('/a/./b', out.data) == -1
	assert decoded('%2e%2e%2fetc', out.data) == -1
	assert decoded('/%2e%2e%2fetc', out.data) == -1
	assert decoded('/%2e%2e/etc', out.data) == -1
	assert decoded('/a/%2E', out.data) == -1
	assert decoded('/.../x', out.data) == -1
	assert decoded('/a./x', out.data) == -1
	assert decoded('/a%20/x', out.data) == -1
	assert decoded('/a:b', out.data) == -1
	assert decoded('/c%3a/x', out.data) == -1
	assert decoded('/CON', out.data) == -1
	assert decoded('/x/nul.txt', out.data) == -1
	assert decoded('/Com1.tar.gz', out.data) == -1
	assert decoded('/lpt9 .x', out.data) == -1
	assert decoded('/aux/b', out.data) == -1
	assert decoded('/console', out.data) == 8
	assert decoded('/com10', out.data) == 6
	assert decoded('/.well-known/x', out.data) == 14
	assert decoded('/a%2fb', out.data) == -1
	assert decoded('/a%00b', out.data) == -1
	assert decoded('/a\\b', out.data) == -1
	assert decoded('relative', out.data) == -1
	assert decoded('/a%zz', out.data) == -1
	assert decoded('/ok/../..', out.data) == -1
	assert decoded('/', out.data) == 1
	assert decoded('/a..b/c', out.data) == 7
	out.free()
}

fn test_content_type_of_path() {
	p :: '/dir/file.PNG'
	assert http.content_type_of_path(p.str, int(p.len)) == 'image/png'
	q :: '/dir/noext'
	assert http.content_type_of_path(q.str, int(q.len)) == mime.c_default_type
	r :: '/a/b.WebManifest'
	assert http.content_type_of_path(r.str, int(r.len)) == 'application/manifest+json; charset=utf-8'
	u :: '/a/b.unknown'
	assert http.content_type_of_path(u.str, int(u.len)) == mime.c_default_type
}

fn test_date() {
	b := []u8{len: 64}
	n := http.format_date(i64(784111777), b.data, 64)
	assert n == http.c_date_len
	assert http.raw_str(b.data, n) == 'Sun, 06 Nov 1994 08:49:37 GMT'
	assert http.format_date(i64(0), b.data, 64) == http.c_date_len
	assert http.raw_str(b.data, http.c_date_len) == 'Thu, 01 Jan 1970 00:00:00 GMT'

	http.format_date(i64(253402300799), b.data, 64)
	assert http.raw_str(b.data, http.c_date_len) == 'Fri, 31 Dec 9999 23:59:59 GMT'
	http.format_date(i64(9223372036854775807), b.data, 64)
	assert http.raw_str(b.data, http.c_date_len) == 'Fri, 31 Dec 9999 23:59:59 GMT'
	http.format_date(i64(-62167219200), b.data, 64)
	assert http.raw_str(b.data, http.c_date_len) == 'Sat, 01 Jan 0000 00:00:00 GMT'
	http.format_date(i64(-9223372036854775807), b.data, 64)
	assert http.raw_str(b.data, http.c_date_len) == 'Sat, 01 Jan 0000 00:00:00 GMT'
	b.free()

	dc := http.DateCache{}
	assert dc.date_now(i64(784111777)) == 'Sun, 06 Nov 1994 08:49:37 GMT'
	assert dc.date_now(i64(0)) == 'Thu, 01 Jan 1970 00:00:00 GMT'
}

fn test_no_leaks() {
	la := leak.make_allocator()
	a :: la.allocator()
	b := strings.new_builder(2, a)
	b.write_string('grows past its first capacity')
	http.write_error(b, .http_1_1, status: .not_found)
	b.free()

	r := http.new_request(a)
	req :: 'GET / HTTP/1.1\r\nHost: h\r\n\r\n'
	assert r.parse(req.str, int(req.len), 8000) == .ok
	assert r.path_eq('/')
	http.free_request(r, a)

	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_response() {
	b := strings.new_builder(256, mem.default_allocator())
	http.write_text(b, .http_1_1, 'hi', status: .ok, date: 'D')
	head :: 'HTTP/1.1 200 OK\r\nDate: D\r\n'
	expect :: '${head}Content-Type: text/plain; charset=utf-8\r\nContent-Length: 2\r\n\r\nhi'@temp
	assert b.str_view() == expect

	b.clear()
	http.write_response(b, .http_1_1, nil, 0,
		status:     .no_content
		server:     'S'
		keep_alive: false
	)
	assert b.str_view() == 'HTTP/1.1 204 No Content\r\nServer: S\r\nConnection: close\r\n\r\n'

	b.clear()
	assert http.write_redirect(b, .http_1_1, '/there', status: .found)
	assert b.str_view() == 'HTTP/1.1 302 Found\r\nLocation: /there\r\nContent-Length: 0\r\n\r\n'

	b.clear()
	assert !http.write_redirect(b, .http_1_1, '/x\r\nSet-Cookie: a=b', status: .found)
	assert b.str_view() == ''

	b.clear()
	http.write_error(b, .http_1_1, status: .not_found, keep_alive: false)
	plain :: 'Content-Type: text/plain; charset=utf-8\r\nContent-Length: 14\r\nConnection: close\r\n\r\n404 Not Found\n'
	assert b.str_view() == 'HTTP/1.1 404 Not Found\r\n${plain}'@temp

	b.clear()
	http.write_error(b, .http_1_1, status: .not_found, content_type: 'text/html; charset=utf-8')
	assert b.str_view().ends_with('\r\n\r\n<!doctype html><title>404 Not Found</title>\n')
	b.free()
}

fn test_query_encoding() {
	b := strings.new_builder(64, mem.default_allocator())
	s :: 'a b&c=d'
	http.encode_component(b, s.str, int(s.len))
	assert b.str_view() == 'a%20b%26c%3Dd'
	b.free()

	out := []u8{len: 64}
	e :: 'a%20b+c%3Dd!'
	n :: http.decode_component(e.str, http.Slice{off: 0, len: int(e.len)}, out.data, 64)
	assert http.raw_str(out.data, n) == 'a b c=d!'
	out.free()
}

fn test_response_head() {
	h := http.ResponseHead{}
	res :: 'HTTP/1.1 200 OK\r\nContent-Length: 4\r\nContent-Type: text/plain\r\n\r\nbody'
	assert response_of(res, &h) == .ok
	assert h.code == 200
	assert h.content_length == i64(4)
	assert !h.chunked
	assert h.keep_alive
	assert h.has_body()
	assert http.slice_eq(h.buf, h.reason, 'OK')
	assert h.header_eq_ci('content-type', 'text/plain')
	assert h.head_len == int(res.len) - 4

	ch :: 'HTTP/1.1 500 Internal Server Error\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n'
	assert response_of(ch, &h) == .ok
	assert h.code == 500
	assert h.chunked
	assert !h.keep_alive
	assert http.slice_eq(h.buf, h.reason, 'Internal Server Error')

	nm :: 'HTTP/1.1 304 Not Modified\r\nContent-Length: 7\r\n\r\n'
	assert response_of(nm, &h) == .ok
	assert h.content_length == i64(0)
	assert !h.has_body()

	assert response_of('HTTP/1.1 200\r\n\r\n', &h) == .ok
	assert h.code == 200 && h.reason.len == 0
	assert response_of('HTTP/1.1 2000 OK\r\n\r\n', &h) == .bad_request
	assert response_of('HTTP/1.1 200OK\r\n\r\n', &h) == .bad_request
	assert response_of('HTTP/1.1 200 OK\nX: 1\n\n', &h) == .bad_request
	h.reset()
	assert h.parse(res.str, 8, false) == .incomplete
	assert response_of('HTTP/1.1 xyz Bad\r\n\r\n', &h) == .bad_request
	assert response_of('HTTP/0.9 200 OK\r\n\r\n', &h) == .unsupported_version

	eof :: 'HTTP/1.0 200 OK\r\n\r\nsome bytes'
	assert response_of(eof, &h) == .ok
	assert h.content_length == i64(-1)
	assert !h.chunked
	assert h.is_body_until_close()
	assert !h.keep_alive
}

fn test_response_framing() {
	h := http.ResponseHead{}
	assert response_of('HTTP/1.1 200 OK\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\n', &h) == .bad_request
	assert response_of('HTTP/1.1 200 OK\r\nContent-Length: 1\r\nContent-Length: 1\r\n\r\n', &h) == .bad_request
	assert response_of('HTTP/1.1 200 OK\r\nContent-Length: 1, 1\r\n\r\n', &h) == .bad_request

	both :: 'HTTP/1.1 200 OK\r\nContent-Length: 5\r\nTransfer-Encoding: chunked\r\n\r\n'
	assert response_of(both, &h) == .ok
	assert h.chunked
	assert h.content_length == i64(-1)
	assert !h.keep_alive

	assert response_of('HTTP/1.1 200 OK\r\nTransfer-Encoding: xchunked\r\n\r\n', &h) == .ok
	assert !h.chunked
	assert h.is_body_until_close()
	assert response_of('HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked, gzip\r\n\r\n', &h) == .ok
	assert !h.chunked
	assert response_of('HTTP/1.1 200 OK\r\nTransfer-Encoding: gzip\r\nTransfer-Encoding: chunked\r\n\r\n', &h) == .ok
	assert h.chunked

	assert response_of('HTTP/1.1 200 OK\r\nContent-Length: 3\r\nConnection: closed\r\n\r\n', &h) == .ok
	assert h.keep_alive

	assert response_of('HTTP/1.1 100 Continue\r\n\r\n', &h) == .ok
	assert h.is_informational()
	assert !h.has_body()
	assert response_of('HTTP/1.1 101 Switching Protocols\r\n\r\n', &h) == .ok
	assert !h.is_informational()
	assert response_of('HTTP/1.1 204 No Content\r\n\r\n', &h) == .ok
	assert !h.has_body()
	assert h.keep_alive

	head :: 'HTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\n'
	h.reset()
	assert h.parse(head.str, int(head.len), true) == .ok
	assert !h.has_body()
	assert h.keep_alive
}

fn test_find_head() {
	a :: 'GET / HTTP/1.1\r\n\r\nx'
	assert http.find_head(a.str, int(a.len), 0) == 18
	assert http.find_head(a.str, int(a.len), 14) == 18
	b :: 'GET / HTTP/1.1\n\nx'
	assert http.find_head(b.str, int(b.len), 0) == 16
	c :: 'GET / HTTP/1.1\r\n'
	assert http.find_head(c.str, int(c.len), 0) == -1
}

fn test_teapot() {
	assert http.Status.im_a_teapot.code() == 418
	assert http.Status.im_a_teapot.reason() == "I'm a teapot"
	assert http.status_of(418) or { .ok } == .im_a_teapot
}

fn test_status_and_methods() {
	assert http.status_of(451) or { .ok } == .unavailable_for_legal_reasons
	assert http.Status.early_hints.reason() == 'Early Hints'
	assert http.Status.created.is_success() && !http.Status.created.is_error()
	assert http.Status.found.is_redirect()
	assert http.Status.bad_gateway.is_error()
	m :: 'PROPFIND'
	assert http.parse_method(m.str, int(m.len)) == .propfind
	v :: 'VERSION-CONTROL'
	assert http.parse_method(v.str, int(v.len)) == .version_control
	assert http.Method.mkcol.name() == 'MKCOL'
	assert http.Method.propfind.is_safe()
	x :: 'BREW'
	assert http.parse_method(x.str, int(x.len)) == .unknown
}

fn test_version_of() {
	assert http.version_of('HTTP/1.0') or { .http_1_1 } == .http_1_0
	assert http.version_of('HTTP/1.1') or { .http_1_0 } == .http_1_1
	if _ := http.version_of('HTTP/2.0') {
		assert false
	}
}

fn test_forms() {
	la := leak.make_allocator()
	a :: la.allocator()
	form := http.parse_form('a=1&b=x+y%21&&c&a=2&bad=%zz', a)
	assert form.len == 3
	assert form['a'] == '2'
	assert form['b'] == 'x y!'
	assert form['c'] == ''
	for key, value in form {
		a.free(key.str)
		a.free(value.str)
	}
	form.free()
	data := #{'name': 'W lang', 'q': 'a&b'}
	encoded :: http.url_encode_form_data(data, a)
	assert encoded == 'name=W%20lang&q=a%26b'
	a.free(encoded.str)
	data.free()
	assert la.ok(), la.summary(context.temp_allocator)
}
