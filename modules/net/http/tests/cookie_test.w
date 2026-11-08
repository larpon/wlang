$import net.http
$import time

fn expect_set_cookie(c http.Cookie, raw string) {
	got :: c.str()
	assert got == raw, '${c.name}: ${got}'
}

fn test_write_set_cookies() {
	expect_set_cookie(http.Cookie{name: 'cookie-1', value: 'v1'}, 'cookie-1=v1')
	expect_set_cookie(http.Cookie{name: 'cookie-2', value: 'two', max_age: 3600}, 'cookie-2=two; Max-Age=3600')
	expect_set_cookie(http.Cookie{
		name:   'cookie-3'
		value:  'three'
		domain: '.example.com'
	}, 'cookie-3=three; domain=example.com')
	expect_set_cookie(http.Cookie{
		name:  'cookie-4'
		value: 'four'
		path:  '/restricted/'
	}, 'cookie-4=four; path=/restricted/')
	expect_set_cookie(http.Cookie{name: 'cookie-5', value: 'five', domain: 'wrong;bad.abc'}, 'cookie-5=five')
	expect_set_cookie(http.Cookie{name: 'cookie-6', value: 'six', domain: 'bad-.abc'}, 'cookie-6=six')
	expect_set_cookie(http.Cookie{name: 'cookie-8', value: 'eight', domain: '::1'}, 'cookie-8=eight')
	expect_set_cookie(http.Cookie{
		name:    'cookie-9'
		value:   'expiring'
		expires: time.unix_nanosecond(1257894000, 0)
	}, 'cookie-9=expiring; expires=Tue, 10 Nov 2009 23:00:00 GMT')
	expect_set_cookie(http.Cookie{
		name:      'cookie-12'
		value:     'samesite-default'
		same_site: .same_site_default_mode
	}, 'cookie-12=samesite-default; SameSite')
	expect_set_cookie(http.Cookie{
		name:      'cookie-13'
		value:     'samesite-lax'
		same_site: .same_site_lax_mode
	}, 'cookie-13=samesite-lax; SameSite=Lax')
	expect_set_cookie(http.Cookie{
		name:      'cookie-14'
		value:     'samesite-strict'
		same_site: .same_site_strict_mode
	}, 'cookie-14=samesite-strict; SameSite=Strict')
	expect_set_cookie(http.Cookie{
		name:      'cookie-15'
		value:     'samesite-none'
		same_site: .same_site_none_mode
	}, 'cookie-15=samesite-none; SameSite=None')
	expect_set_cookie(http.Cookie{
		name:      'cookie-16'
		value:     'all'
		path:      '/'
		max_age:   -1
		http_only: true
		secure:    true
	}, 'cookie-16=all; path=/; Max-Age=0; HttpOnly; Secure')

	// spaces and commas are disallowed by RFC 6265 but common in the wild
	expect_set_cookie(http.Cookie{name: 'special-1', value: 'a z'}, 'special-1=a z')
	expect_set_cookie(http.Cookie{name: 'special-2', value: ' z'}, 'special-2=" z"')
	expect_set_cookie(http.Cookie{name: 'special-3', value: 'a '}, 'special-3="a "')
	expect_set_cookie(http.Cookie{name: 'special-4', value: ' '}, 'special-4=" "')
	expect_set_cookie(http.Cookie{name: 'special-5', value: 'a,z'}, 'special-5=a,z')
	expect_set_cookie(http.Cookie{name: 'special-6', value: ',z'}, 'special-6=",z"')
	expect_set_cookie(http.Cookie{name: 'special-7', value: 'a,'}, 'special-7="a,"')
	expect_set_cookie(http.Cookie{name: 'special-8', value: ','}, 'special-8=","')
	expect_set_cookie(http.Cookie{name: 'empty-value', value: ''}, 'empty-value=')
	expect_set_cookie(http.Cookie{name: ''}, '')
	expect_set_cookie(http.Cookie{name: '\t'}, '')
	expect_set_cookie(http.Cookie{name: '\r'}, '')
	expect_set_cookie(http.Cookie{name: 'a\nb', value: 'v'}, '')
	expect_set_cookie(http.Cookie{name: 'a\rb', value: 'v'}, '')

	expect_set_cookie(http.Cookie{name: 'complex-value', value: 'a b,c;d'}, 'complex-value="a b,cd"')
	expect_set_cookie(http.Cookie{name: 'injection', value: 'x\r\nSet-Cookie: evil=1'}, 'injection=xSet-Cookie: evil=1')
}

fn test_sanitize_cookie_value() {
	assert http.sanitize_cookie_value('plain') == 'plain'
	assert http.sanitize_cookie_value(' lead') == '" lead"'
	assert http.sanitize_cookie_value('q"uo\\te') == 'quote'
	assert http.sanitize_cookie_value('') == ''
}

fn test_read_cookies() {
	h := http.make_header()
	h.add(.cookie, 'a=1; b="two" ;c=3')
	h.add_custom('cookie', 'bad name=x; d=; e="unbalanced')!
	cookies := http.read_cookies(&h, '')
	assert cookies.len == 4
	assert cookies[0].name == 'a' && cookies[0].value == '1'
	assert cookies[1].name == 'b' && cookies[1].value == 'two'
	assert cookies[2].name == 'c' && cookies[2].value == '3'
	assert cookies[3].name == 'd' && cookies[3].value == ''
	only_b := http.read_cookies(&h, 'b')
	assert only_b.len == 1 && only_b[0].value == 'two'
	h.free()
}

fn test_read_set_cookies() {
	h := http.make_header()
	h.add(.set_cookie, 'id=a3fWa; Expires=Wed, 21 Oct 2015 07:28:00 GMT; Secure; HttpOnly; SameSite=Lax')
	h.add(.set_cookie, 'sess="q"; Domain=.example.com; Path=/docs; Max-Age=60; Priority=High')
	h.add(.set_cookie, 'gone=1; Max-Age=0; SameSite=whatever')
	h.add(.set_cookie, 'noequals')
	h.add(.set_cookie, 'bad;=x')
	h.add(.set_cookie, 'lead=1; Max-Age=007')
	cookies := http.read_set_cookies(&h)
	assert cookies.len == 4
	id :: cookies[0]
	assert id.name == 'id' && id.value == 'a3fWa'
	assert id.raw_expires == 'Wed, 21 Oct 2015 07:28:00 GMT'
	assert id.secure && id.http_only && id.same_site == .same_site_lax_mode
	sess :: cookies[1]
	assert sess.value == 'q' && sess.domain == '.example.com' && sess.path == '/docs' && sess.max_age == 60
	assert sess.unparsed == ['Priority=High']
	gone :: cookies[2]
	assert gone.max_age == -1 && gone.same_site == .same_site_default_mode
	lead :: cookies[3]
	assert lead.max_age == 0 // a leading zero leaves `Max-Age` out
	h.free()
}

fn test_is_cookie_domain_name() {
	assert http.is_cookie_domain_name('example.com')
	assert http.is_cookie_domain_name('.example.com')
	assert http.is_cookie_domain_name('a-b.example.com')
	assert !http.is_cookie_domain_name('')
	assert !http.is_cookie_domain_name('127.0.0.1')
	assert !http.is_cookie_domain_name('-bad.com')
	assert !http.is_cookie_domain_name('bad-.com')
	assert !http.is_cookie_domain_name('a..b')
	assert !http.is_cookie_domain_name('under_score.com')
}
