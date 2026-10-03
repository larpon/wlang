enum Kind {
	dollar
	at
	ident
	eof
}

fn classify(ch rune) string {
	return match ch {
		` `, `\t`, `\r` { 'ws' }
		`a`, `b`, `c` { 'abc' }
		else { 'other' }
	}
}

fn test_match_multi_value_cases() {
	assert classify(`\t`) == 'ws'
	assert classify(` `) == 'ws'
	assert classify(`b`) == 'abc'
	assert classify(`z`) == 'other'

	n := 2
	r := match n {
		1, 2 { 'low' }
		3, 4 { 'high' }
		else { 'other' }
	}
	assert r == 'low'

	s := match 'two' {
		'one', 'two' { 12 }
		'three' { 3 }
		else { 0 }
	}
	assert s == 12

	k := Kind.at
	kind := match k {
		.dollar, .at { 'sigil' }
		.ident, .eof { 'other' }
	}
	assert kind == 'sigil'

	m := match 9 {
		1, 2, 3 { 'a' }
		9 { 'nine' }
		else { 'b' }
	}
	assert m == 'nine'
}
