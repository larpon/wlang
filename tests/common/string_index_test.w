fn first(s string) u8 {
	return s[0]
}

struct Person {
	name string
}

fn test_string_index() {
	s := 'abc'
	assert s[0] == `a`
	assert s[1] == `b`
	assert s[2] == `c`

	i := 1
	assert s[i] == `b`
	assert s[i + 1] == `c`
	assert s[i].ascii_str() == 'b'

	assert first('xyz') == `x`

	n := Person{name: 'wlang'}
	assert n.name[0] == `w`
	assert n.name[4] == `g`

	// `or { }` fallback form
	assert s[1] or { `z` } == `b`
	assert s[9] or { `z` } == `z`
	assert s[-1] or { `z` } == `z`
	assert n.name[i + 10] or { `!` } == `!`
}
