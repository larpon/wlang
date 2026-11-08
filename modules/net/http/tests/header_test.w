$import mem.leak
$import net.http

fn test_header_new() {
	h := http.make_header(http.HeaderConfig{key: .accept, value: 'nothing'}, http.HeaderConfig{
		key:   .expires
		value: 'yesterday'
	})
	assert h.contains(.accept)
	assert h.contains(.expires)
	assert h.get(.accept) or { '' } == 'nothing'
	assert h.get(.expires) or { '' } == 'yesterday'
	h.free()
}

fn test_header_invalid_key() {
	h := http.make_header()
	h.add_custom('space is invalid', ':(') or {
		assert err.code == 1
		h.add_custom('', 'x') or {
			assert err.code == 2
			h.free()
			return
		}
	}
	assert false
}

fn test_header_adds_multiple() {
	h := http.make_header()
	h.add(.accept, 'one')
	h.add(.accept, 'two')
	assert h.values(.accept) == ['one', 'two']
	h.free()
}

fn test_header_get() {
	// `.dnt` is all caps (`DNT`)
	h := http.make_header(http.HeaderConfig{key: .dnt, value: 'one'})
	h.add_custom('dnt', 'two')!
	assert h.get_custom('dnt') or { '' } == 'one'
	assert h.get_custom('dnt', exact: true) or { '' } == 'two'
	h.free()
}

fn test_header_set() {
	h := http.make_header(http.HeaderConfig{key: .dnt, value: 'one'}, http.HeaderConfig{key: .dnt, value: 'two'})
	assert h.values(.dnt) == ['one', 'two']
	h.set_custom('DNT', 'three')!
	assert h.values(.dnt) == ['three']
	h.set(.accept, 'a')
	assert h.values(.accept) == ['a']
	h.free()
}

fn test_header_delete() {
	h := http.make_header(http.HeaderConfig{key: .dnt, value: 'one'}, http.HeaderConfig{key: .dnt, value: 'two'})
	assert h.values(.dnt) == ['one', 'two']
	h.delete(.dnt)
	assert h.values(.dnt).len == 0
	h.delete(.dnt)
	assert h.values(.dnt).len == 0
	assert !h.contains(.dnt)
	h.free()
}

fn test_custom_header() {
	h := http.make_header()
	h.add_custom('AbC', 'dEf')!
	h.add_custom('aBc', 'GhI')!
	assert h.custom_values('AbC', exact: true) == ['dEf']
	assert h.custom_values('aBc', exact: true) == ['GhI']
	assert h.custom_values('ABC') == ['dEf', 'GhI']
	assert h.custom_values('abc') == ['dEf', 'GhI']
	assert h.keys() == ['AbC', 'aBc']
	h.delete_custom('AbC')

	h.add_custom('abc', 'def')!
	assert h.custom_values('abc') == ['def']
	assert h.custom_values('ABC') == ['def']
	assert h.keys() == ['abc']
	h.delete_custom('abc')

	h.add_custom('accEPT', '*/*')!
	assert h.custom_values('ACCept') == ['*/*']
	assert h.values(.accept) == ['*/*']
	assert h.keys() == ['accEPT']
	h.free()
}

fn test_contains_custom() {
	h := http.make_header()
	h.add_custom('Hello', 'world')!
	assert h.contains_custom('hello')
	assert h.contains_custom('HELLO')
	assert h.contains_custom('Hello', exact: true)
	assert !h.contains_custom('hello', exact: true)
	assert !h.contains_custom('HELLO', exact: true)
	h.free()
}

fn test_get_custom() {
	h := http.make_header()
	h.add_custom('Hello', 'world')!
	assert h.get_custom('hello') or { '' } == 'world'
	assert h.get_custom('HELLO') or { '' } == 'world'
	assert h.get_custom('Hello', exact: true) or { '' } == 'world'
	if _ := h.get_custom('hello', exact: true) {
		assert false
	}
	if _ := h.get_custom('HELLO', exact: true) {
		assert false
	}
	h.free()
}

fn test_starting_with() {
	h := http.make_header()
	h.add_custom('Hello-1', 'world')!
	h.add_custom('Hello-21', 'world')!
	assert h.starting_with('Hello-') or { '' } == 'Hello-1'
	assert h.starting_with('Hello-2') or { '' } == 'Hello-21'
	if _ := h.starting_with('Bye') {
		assert false
	}
	h.free()
}

fn test_custom_values() {
	h := http.make_header()
	h.add_custom('Hello', 'world')!
	assert h.custom_values('hello') == ['world']
	assert h.custom_values('HELLO') == ['world']
	assert h.custom_values('Hello', exact: true) == ['world']
	assert h.custom_values('hello', exact: true).len == 0
	assert h.custom_values('HELLO', exact: true).len == 0
	h.free()
}

fn test_keys_of_mixed_case() {
	h := http.make_header()
	h.add_custom('accept', 'foo')!
	h.add(.accept, 'bar')
	assert h.values(.accept) == ['foo', 'bar']
	assert h.keys().len == 2
	h.add_custom('foo-BAR', 'foo')!
	h.add_custom('FOO-bar', 'bar')!
	assert h.custom_values('foo-bar') == ['foo', 'bar']
	assert h.keys().len == 4
	h.free()
}

fn test_render() {
	h := http.make_header()
	h.add_custom('accept', 'foo')!
	h.add_custom('Accept', 'bar')!
	h.add(.accept, 'baz')
	h.add(.host, 'host')
	h.add_custom('x-my-HEADER', 'v')!

	plain :: h.render()
	assert plain == 'accept: foo\r\nAccept: bar\r\nAccept: baz\r\nHost: host\r\nx-my-HEADER: v\r\n'

	title_cased :: h.render(title_case: true)
	assert title_cased == 'Accept: foo\r\nAccept: bar\r\nAccept: baz\r\nHost: host\r\nX-My-Header: v\r\n'

	lower :: h.render(lower_case: true)
	assert lower == 'accept: foo\r\naccept: bar\r\naccept: baz\r\nhost: host\r\nx-my-header: v\r\n'
	h.free()
}

fn test_str() {
	h := http.make_header()
	h.add(.accept, 'text/html')
	h.add_custom('Accept', 'image/jpeg')!
	h.add_custom('X-custom', 'Hello')!
	assert h.str() == 'Accept: text/html\r\nAccept: image/jpeg\r\nX-custom: Hello\r\n'
	h.free()
}

fn test_header_from_map() {
	h := http.make_header_from_map(#{
		.accept: 'nothing'
		.expires: 'yesterday'
	})
	assert h.contains(.accept)
	assert h.contains(.expires)
	assert h.get(.accept) or { '' } == 'nothing'
	assert h.get(.expires) or { '' } == 'yesterday'
	h.free()
}

fn test_custom_header_from_map() {
	h := http.make_custom_header_from_map(#{
		'Server': 'W'
		'foo': 'bar'
	})!
	assert h.contains_custom('server')
	assert h.contains_custom('foo')
	assert h.get_custom('server') or { '' } == 'W'
	assert h.get_custom('foo') or { '' } == 'bar'
	h.free()
	bad := http.make_custom_header_from_map(#{
		'bad key': 'x'
	}) or {
		assert err.code == 1
		return
	}
	bad.free()
	assert false
}

fn test_header_join() {
	h1 := http.make_header_from_map(#{
		.accept: 'nothing'
		.expires: 'yesterday'
	})
	h2 := http.make_custom_header_from_map(#{
		'Server': 'W'
		'foo': 'bar'
	})!
	h3 := h1.join(&h2)
	// `h1` and `h2` are unchanged
	assert h1.contains(.accept) && h1.contains(.expires)
	assert !h1.contains_custom('Server') && !h1.contains_custom('foo')
	assert !h2.contains(.accept) && !h2.contains(.expires)
	assert h2.contains_custom('Server') && h2.contains_custom('foo')
	assert h3.contains(.accept) && h3.contains(.expires)
	assert h3.contains_custom('Server') && h3.contains_custom('foo')
	h1.free()
	h2.free()
	h3.free()
}

fn test_set_cookie() {
	// multiple `Set-Cookie` fields should be on separate lines when rendered
	h := http.make_header()
	h.add(.set_cookie, 'foo')
	h.add(.set_cookie, 'bar')
	assert h.render() == 'Set-Cookie: foo\r\nSet-Cookie: bar\r\n'
	h.free()
}

fn test_common_header_names() {
	assert http.CommonHeader.www_authenticate.name() == 'WWW-Authenticate'
	assert http.CommonHeader.x_xss_protection.name() == 'X-XSS-Protection'
	assert http.common_header_of('content-TYPE') or { .accept } == .content_type
	if _ := http.common_header_of('x-unknown') {
		assert false
	}
}

fn test_to_header() {
	r := http.Request{}
	req :: 'GET / HTTP/1.1\r\nHost: h\r\nX-A: 1\r\nX-A: 2\r\n\r\n'
	assert r.parse(req.str, int(req.len), 8000) == .ok
	h := r.to_header()
	assert h.get(.host) or { '' } == 'h'
	assert h.custom_values('x-a') == ['1', '2']
	h.free()

	resp_head := http.ResponseHead{}
	resp :: 'HTTP/1.1 200 OK\r\nSet-Cookie: a=b\r\nContent-Length: 0\r\n\r\n'
	assert resp_head.parse(resp.str, int(resp.len), false) == .ok
	rh := resp_head.to_header()
	assert rh.get(.set_cookie) or { '' } == 'a=b'
	assert rh.keys() == ['Set-Cookie', 'Content-Length']
	rh.free()
}

fn test_no_leaks() {
	la := leak.make_allocator()
	a :: la.allocator()
	h := http.make_header(http.HeaderConfig{key: .accept, value: 'x'}, a)
	h.add_custom('X-One', 'one')!
	h.add_custom('x-one', 'two')!
	h.set_custom('X-ONE', 'three')!
	h.add(.set_cookie, 'id=1; Path=/')
	h.delete(.accept)
	rendered :: h.render(title_case: true, a: a)
	assert rendered == 'X-One: three\r\nSet-Cookie: id=1; Path=/\r\n'
	a.free(rendered.str)
	values := h.custom_values('x-one', a: a)
	values.free()
	keys := h.keys(a)
	keys.free()
	other := http.make_header(a)
	other.add(.cookie, 'a=1; b=2')
	joined := h.join(&other, a)
	cookies := http.read_cookies(&joined, '', a)
	assert cookies.len == 2
	for c in cookies {
		set_cookie :: c.str(a)
		a.free(set_cookie.str)
		c.free()
	}
	cookies.free()
	set_cookies := http.read_set_cookies(&joined, a)
	assert set_cookies.len == 1
	for c in set_cookies {
		c.free()
	}
	set_cookies.free()
	joined.free()
	other.free()
	h.free()
	assert la.ok(), la.summary(context.temp_allocator)
}
