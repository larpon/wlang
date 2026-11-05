fn test_string_interp_join() {
	a :: 'foo'
	b :: 'bar'
	n :: 42
	assert '${a}${b}' == 'foobar'
	assert '${a}-${b}-${n}' == 'foo-bar-42'
	assert 'x=${n}, y=${n + 1}' == 'x=42, y=43'
	assert '${a}' == 'foo'
	assert 'plain' == 'plain'
	assert '${n}${n}${n}${n}${n}' == '4242424242'
	assert 'a${a}b${b}c${n}d' == 'afoobbarc42d'
	println('ok')
}
