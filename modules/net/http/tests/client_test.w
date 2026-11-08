$import mem
$import mem.leak
$import net
$import strings
$import net.http

$test {
	backends: c // TODO: VM does not use real threads which give some issues with blocking I/O :(
}

c_requests :: 9

fn serve(listener &net.TcpListener, count int) {
	for _ in 0..count {
		peer := net.Addr{}
		sock := listener.accept(&peer) or { return }
		buf := strings.new_builder(4096)
		r := http.new_request()
		for {
			buf.reserve(4096)
			st := net.IOResult.ok
			got :: net.read_nonblocking(sock.fd, &u8(buf.data) + buf.len, buf.cap - buf.len, &st)
			if st != .ok {
				break
			}
			buf.len += got
			if r.parse(&u8(buf.data), buf.len, 8000) == .ok {
				body_len :: if r.content_length > 0 { int(r.content_length) } else { 0 }
				if buf.len >= r.head_len + body_len {
					break
				}
			}
		}
		out := strings.new_builder(512)
		answer(out, r, &u8(buf.data) + r.head_len)
		sent := 0
		for sent < out.len {
			st := net.IOResult.ok
			sent += net.write_nonblocking(sock.fd, &u8(out.data) + sent, out.len - sent, &st)
			if st != .ok {
				break
			}
		}
		sock.close()
		out.free()
		http.free_request(r)
		buf.free()
	}
}

fn answer(out strings.Builder, r &http.Request, body &u8) {
	path :: r.path_str()
	if path == '/hello' {
		http.write_text(out, .http_1_1, 'hello', keep_alive: false)
	} else if path == '/redirect' {
		http.write_redirect(out, .http_1_1, '/hello', status: .found, keep_alive: false)
	} else if path == '/chunked' {
		out.write_string('HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n')
		out.write_string('4\r\nWiki\r\n5\r\npedia\r\n0\r\n\r\n')
	} else if path == '/close' {
		out.write_string('HTTP/1.1 200 OK\r\nConnection: close\r\n\r\nuntil close')
	} else if path == '/cookie' {
		http.write_text(out, .http_1_1, '', keep_alive: false, extra: 'Set-Cookie: id=7; Path=/\r\n')
	} else if path == '/echo' {
		ctype :: http.slice_str(r.buf, r.header('Content-Type'))
		reply := '${r.method.name()} ${ctype} ${r.target_str()} ${http.raw_str(body, int(r.content_length))}'
		http.write_text(out, .http_1_1, reply, keep_alive: false)
	} else {
		http.write_error(out, .http_1_1, status: .not_found, keep_alive: false)
	}
}

fn test_client() {
	listener := net.tcp_listen(net.addr_loopback(0), 8) or { panic(err.msg()) }
	local :: listener.local_addr() or { panic(err.msg()) }
	server := spawn serve(&listener, c_requests)
	base :: 'http://127.0.0.1:${local.port}'
	la := leak.make_allocator()
	a :: la.allocator()

	hello := http.get('${base}/hello', a) or { panic(err.msg()) }
	assert hello.status_code == 200
	assert hello.status() or { .not_found } == .ok
	assert hello.body == 'hello'
	assert hello.header.get(.content_type) or { '' } == 'text/plain; charset=utf-8'
	hello.free()

	redirected := http.get('${base}/redirect', a) or { panic(err.msg()) }
	assert redirected.status_code == 200 && redirected.body == 'hello'
	redirected.free()

	chunked := http.get('${base}/chunked', a) or { panic(err.msg()) }
	assert chunked.body == 'Wikipedia'
	chunked.free()

	until_close := http.get('${base}/close', a) or { panic(err.msg()) }
	assert until_close.body == 'until close'
	until_close.free()

	with_cookie := http.get('${base}/cookie', a) or { panic(err.msg()) }
	cookies := with_cookie.cookies(a)
	assert cookies.len == 1 && cookies[0].name == 'id' && cookies[0].value == '7'
	cookies.free()
	with_cookie.free()

	posted := http.post_json('${base}/echo', '{"a":1}', a) or { panic(err.msg()) }
	assert posted.body == 'POST application/json /echo {"a":1}'
	posted.free()

	form := http.post_form('${base}/echo', #{'q': 'a b'}, a) or { panic(err.msg()) }
	assert form.body == 'POST application/x-www-form-urlencoded /echo q=a%20b'
	form.free()

	with_params := http.fetch(url: '${base}/echo?x=1', method: .put, params: #{'y': '2'}, a: a) or { panic(err.msg()) }
	assert with_params.body == 'PUT  /echo?x=1&y=2 '
	with_params.free()

	server.wait()
	listener.close()
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_unsupported_url() {
	failed := false
	res := http.get('https://example.com/', mem.default_allocator()) or {
		failed = true
		http.Response{}
	}
	assert failed
	res.free()
}
