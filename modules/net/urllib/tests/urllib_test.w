$import mem.leak
$import net.urllib

fn str_of(raw string) string {
	u := urllib.parse(raw) or { panic('parse failed: ${raw}'@temp) }
	out :: u.str()
	u.free()
	return out
}

fn parse_fails(raw string) bool {
	u := urllib.parse(raw) or { return true }
	u.free()
	return false
}

fn test_str() {
	assert str_of('https://en.wikipedia.org/wiki/Brazil_(1985_film)') == 'https://en.wikipedia.org/wiki/Brazil_(1985_film)'
}

fn test_escape_unescape() {
	original := 'те ст: т\\%'
	escaped := urllib.query_escape(original)
	assert escaped == '%D1%82%D0%B5+%D1%81%D1%82%3A+%D1%82%5C%25'
	unescaped := urllib.query_unescape(escaped)!
	assert unescaped == original

	original = 'Hellö Wörld@vlang'
	escaped = urllib.query_escape(original)
	assert escaped == 'Hell%C3%B6+W%C3%B6rld%40vlang'
	unescaped = urllib.query_unescape(escaped)!
	assert unescaped == original

	assert urllib.path_escape('a b/c') == 'a%20b%2Fc'
	assert urllib.path_unescape('a+b%2Fc')! == 'a+b/c'
	unescaped = urllib.path_unescape('bad%zz') or { 'failed' }
	assert unescaped == 'failed'
}

fn test_parse_query() {
	q1 := urllib.parse_query('format=%22%25l%3A+%25c+%25t%22')!
	q2 := urllib.parse_query('format="%l:+%c+%t"')!
	assert q1.get('format')? == '"%l: %c %t"'
	assert q2.get('format')? == '"%l: %c %t"'
}

fn test_parse_query_orders() {
	raw :: 'https://someapi.com/endpoint?gamma=zalibaba&tau=1&alpha=alibaba&signature=alibaba123'
	query_one := urllib.parse_query(raw)!
	qvalues := query_one.values()
	assert qvalues == ['zalibaba', '1', 'alibaba', 'alibaba123']
}

fn test_parse_missing_host() {
	assert str_of('http:///') == 'http://///'
}

fn test_parse_none_value() {
	query_one := urllib.parse_query('gamma=zalibaba&tau=1&alpha=alibaba&signature=')!
	qvalues := query_one.values()
	assert qvalues == ['zalibaba', '1', 'alibaba']
	qvalues_map := query_one.to_map()
	assert qvalues_map.len == 4
	assert qvalues_map['gamma'] or { []string{} } == ['zalibaba']
	assert qvalues_map['tau'] or { []string{} } == ['1']
	assert qvalues_map['alpha'] or { []string{} } == ['alibaba']
	assert qvalues_map['signature'] or { []string{} } == ['']
}

fn test_parse_empty_query_one() {
	query_str := 'alibaba'
	query_one := urllib.parse_query(query_str)!
	assert query_one.values().len == 0
	qvalues_map := query_one.to_map()
	assert qvalues_map.len == 1
	assert qvalues_map['alibaba'] or { []string{} } == ['']
	assert query_one.encode() == query_str
}

fn test_parse_empty_query_two() {
	query_one := urllib.parse_query('')!
	assert query_one.values().len == 0
	assert query_one.to_map().len == 0
	assert query_one.encode() == ''
}

fn test_parse() {
	urls := [
		'jdbc:mysql://test_user:ouupppssss@localhost:3306/sakila?profileSQL=true',
		'ftp://ftp.is.co.za/rfc/rfc1808.txt',
		'http://www.ietf.org/rfc/rfc2396.txt#header1',
		'ldap://[2001:db8::7]/c=GB?objectClass=one&objectClass=two',
		'mailto:John.Doe@example.com',
		'news:comp.infosystems.www.servers.unix',
		'tel:+1-816-555-1212',
		'telnet://192.0.2.16:80/',
		'urn:oasis:names:specification:docbook:dtd:xml:4.1.2',
		'foo://example.com:8042/over/there?name=ferret#nose',
		'ftp://2001:0db8:85a3:0000:0000:8a2e:0370:7334/path/file.txt',
		'ws://[2001:0db8:85a3:0000:0000:8a2e:0370:7334]:4000',
		'/2000k/hls/mixed.m3u8',
		'2000k/hls/mixed.m3u8',
		'./2000k:hls/mixed.m3u8',
	]
	for url in urls {
		u := urllib.parse(url)!
		u.free()
	}

	u := urllib.parse('https://joe:pass@www.mydomain.com:8080/som/url?param1=test1&param2=test2&foo=bar#testfragment')!
	assert u.scheme == 'https' && u.hostname() == 'www.mydomain.com' && u.port() == '8080'
	assert u.path == '/som/url' && u.fragment == 'testfragment'
	assert u.user.username == 'joe' && u.user.password == 'pass'
	assert u.raw_query == 'param1=test1&param2=test2&foo=bar'

	base := urllib.parse('https://vip.ffzy-online4.com/20230205/6094_d2720761/index.m3u8')!
	ref := urllib.parse('2000k/hls/mixed.m3u8')!
	v := base.resolve_reference(&ref)!
	assert v.str() == 'https://vip.ffzy-online4.com/20230205/6094_d2720761/2000k/hls/mixed.m3u8'
}

fn test_parse_authority() {
	urls := [
		'ftp://webmaster@www.google.com/',
		'http://j@ne:password@google.com',
		'http://jane:p@ssword@google.com/p@th?q=@go',
	]
	expected := [['webmaster', ''], ['j@ne', 'password'], ['jane', 'p@ssword']]
	for i, url in urls {
		u := urllib.parse(url)!
		assert u.user.username == expected[i][0]
		assert u.user.password == expected[i][1]
	}
}

fn test_parse_slashes() {
	assert str_of('/') == '/'
	assert str_of('//') == '//'
	assert str_of('///') == '///'
}

fn test_resolve_reference_and_request_uri() {
	base := urllib.parse('http://a/b/c/d;p?q')!
	assert base.parse('g')!.str() == 'http://a/b/c/g'
	assert base.parse('../g')!.str() == 'http://a/b/g'
	assert base.parse('./')!.str() == 'http://a/b/c/'
	assert base.parse('?y')!.str() == 'http://a/b/c/d;p?y'
	assert base.parse('#s')!.str() == 'http://a/b/c/d;p?q#s'
	assert base.parse('//g')!.str() == 'http://g'
	assert base.parse('../../../g')!.str() == 'http://a/g'
	assert base.request_uri() == '/b/c/d;p?q'
	assert base.is_abs()
	assert !urllib.parse('/x')!.is_abs()
	q := base.query()
	assert q.get('q')? == ''
	escaped := urllib.parse('/a%2fb')!
	assert escaped.path == '/a/b' && escaped.raw_path == '/a%2fb'
	assert escaped.escaped_path() == '/a%2fb'
}

fn test_debug() {
	u := urllib.parse('http://h/p?q#f')!
	text :: u.debug()
	assert text.contains('  host: h\n') && text.contains('  fragment: f\n')
}

fn test_split_host_port() {
	hp := urllib.split_host_port('[::1]:8080')
	assert hp.host == '::1' && hp.port == '8080'
	plain := urllib.split_host_port('example.com:x')
	assert plain.host == 'example.com:x' && plain.port == ''
	assert urllib.valid_userinfo('jane:p%40ss')
	assert !urllib.valid_userinfo('ja ne')
}

fn test_parse_errors() {
	assert parse_fails('http://a b.com/')
	assert parse_fails('1:x/y')
	assert parse_fails('http://[::1/')
	assert parse_fails('http://h:8x/')
}

fn test_no_leaks() {
	la := leak.make_allocator()
	a :: la.allocator()
	u := urllib.parse('https://jane:p%40ss@[fe80::1%25en0]:8080/a%2fb/c?x=1&y=%20#frag%21', a)!
	s :: u.str(a)
	assert s == 'https://jane:p%40ss@[fe80::1%25en0]:8080/a%2fb/c?x=1&y=%20#frag!'
	a.free(s.str)
	uri :: u.request_uri(a)
	a.free(uri.str)
	host :: u.hostname(a)
	assert host == 'fe80::1%en0'
	a.free(host.str)
	base := urllib.parse('http://a/b/c/d;p?q', a)!
	resolved := base.parse('../g?z#f', a)!
	resolved_str :: resolved.str(a)
	assert resolved_str == 'http://a/b/g?z#f'
	a.free(resolved_str.str)
	copy := u.clone(a)
	copy.free()
	resolved.free()
	base.free()
	bad := urllib.parse('http://a b/', a) or { urllib.URL{} }
	assert bad.scheme.len == 0

	q := u.query(a)
	values := urllib.parse_query('a=1&b=2&a=3;c', a)!
	values.set('b', 'two')
	values.add('d', 'x y')
	values.del('a')
	encoded :: values.encode(a)
	assert encoded == 'b=two&c&d=x+y'
	a.free(encoded.str)
	all := values.get_all('b', a)
	assert all == ['two']
	all.free()
	list := values.values(a)
	list.free()
	m := values.to_map(a)
	for _, arr in m {
		arr.free()
	}
	m.free()
	values.free()
	q.free()
	bad_query := urllib.parse_query('a=%', a) or { urllib.make_values(a) }
	assert bad_query.len == 0
	bad_query.free()
	u.free()
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_lone_percent_in_query_stays() {
	q := urllib.parse_query('a=%zz&b=%2')!
	assert q.get('a')? == '%zz'
	assert q.get('b')? == '%2'
	trailing := urllib.parse_query('b=50%') or { urllib.make_values() }
	assert trailing.len == 0 // a trailing `%` is a malformed escape
}
