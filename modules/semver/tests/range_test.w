// Parts and some tests ported from V's module see modules/semver/LICENSE.md
$import semver

struct Case {
	range string
	yes   []string // in range
	no    []string // not in range
}

// These ranges and their versions *should* follow documentation of npm's `semver` package...
c_cases :: [
	Case{range: '1.1.0', yes: ['1.1.0'], no: ['1.1.1', '1.0.0']},
	Case{range: '=1.1.0', yes: ['1.1.0'], no: ['1.1.1']},
	Case{range: 'v1.1.0', yes: ['1.1.0'], no: ['1.1.1']},
	Case{range: '>=1.0.0', yes: ['1.0.0', '1.1.0'], no: ['0.9.9', '1.0.0-rc.1']},
	Case{range: '>= 1.2.3', yes: ['1.3.0'], no: ['1.2.2']},
	Case{range: '>=1.0.0 <=1.1.0', yes: ['1.1.0'], no: ['1.1.1']},
	Case{range: '>=1.2.3  <2', yes: ['1.3.0'], no: ['2.0.0']},
	Case{range: '>=1.0.0 <3.0.0 >=1.5.0', yes: ['1.6.0'], no: ['1.4.0', '3.0.0']},
	Case{range: '>=1.0.0 <=1.1.0 || >2.0.0 <2.3.4', yes: ['2.3.1', '1.0.5'], no: ['2.0.0', '2.3.4']},
	Case{range: '1.2.3||1.3.0', yes: ['1.3.0', '1.2.3'], no: ['1.2.4']},
	Case{range: '', yes: ['0.0.0', '9.9.9'], no: ['1.0.0-rc.1']},
	Case{range: '*', yes: ['2.3.4'], no: ['1.0.0-rc.1']},
	Case{range: 'x', yes: ['2.3.4'], no: []string{}},
	Case{range: '1.x', yes: ['1.0.0', '1.9.9'], no: ['2.0.0', '0.9.9', '2.0.0-0']},
	Case{range: '1', yes: ['1.5.0'], no: ['2.0.0']},
	Case{range: '1.0.x', yes: ['1.0.5'], no: ['1.5.0', '1.1.0']},
	Case{range: '0.1.x', yes: ['0.1.5'], no: ['0.5.0']},
	Case{range: '1.2', yes: ['1.2.9'], no: ['1.3.0']},
	Case{range: '>1', yes: ['2.0.0'], no: ['1.9.9']},
	Case{range: '>1.2', yes: ['1.3.0'], no: ['1.2.9']},
	Case{range: '>=1.x', yes: ['1.3.0', '2.0.0'], no: ['0.9.0']},
	Case{range: '<1.2', yes: ['1.1.9'], no: ['1.2.0', '1.2.0-rc.1']},
	Case{range: '<=1.2', yes: ['1.2.9'], no: ['1.3.0']},
	Case{range: '<=1', yes: ['1.9.9'], no: ['2.0.0']},
	Case{range: '<*', yes: []string{}, no: ['0.0.0']},
	Case{range: '~1.2.3', yes: ['1.2.3', '1.2.9'], no: ['1.3.0', '1.2.2']},
	Case{range: '~1.0.0', yes: ['1.0.5'], no: ['1.5.0']},
	Case{range: '~1.2', yes: ['1.2.0', '1.2.9'], no: ['1.3.0']},
	Case{range: '~1', yes: ['1.0.0', '1.9.9'], no: ['2.0.0']},
	Case{range: '~>1.2.3', yes: ['1.2.4'], no: ['1.3.0']},
	Case{range: '~1.2.3-beta.2', yes: ['1.2.3-beta.4', '1.2.4'], no: ['1.2.4-beta.2', '1.2.3-beta.1']},
	Case{range: '^1.2.3', yes: ['1.2.3', '1.9.9'], no: ['2.0.0', '1.2.2', '2.0.0-beta']},
	Case{range: '^0.2.3', yes: ['0.2.9'], no: ['0.3.0']},
	Case{range: '^0.0.3', yes: ['0.0.3'], no: ['0.0.4', '0.0.5']},
	Case{range: '^1.2.x', yes: ['1.2.0', '1.9.0'], no: ['2.0.0']},
	Case{range: '^0.0.x', yes: ['0.0.9'], no: ['0.1.0']},
	Case{range: '^0.0', yes: ['0.0.9'], no: ['0.1.0']},
	Case{range: '^1.x', yes: ['1.9.0'], no: ['2.0.0']},
	Case{range: '^0.x', yes: ['0.9.0'], no: ['1.0.0']},
	Case{range: '^1.2.3-beta.2', yes: ['1.2.3-beta.4', '1.9.0'], no: ['1.2.4-beta.2']},
	Case{range: '1.2.3 - 2.3.4', yes: ['1.2.3', '2.3.4'], no: ['2.3.5', '1.2.2']},
	Case{range: '1.2 - 2.3.4', yes: ['1.2.0'], no: ['1.1.9']},
	Case{range: '1.2.3 - 2.3', yes: ['2.3.9'], no: ['2.4.0']},
	Case{range: '1.2.3 - 2', yes: ['2.5.0'], no: ['3.0.0']},
	Case{range: '2.2 - 2.3', yes: ['2.3.4'], no: ['2.4.0']},
]

c_invalid :: [
	'^a',
	'~b',
	'a - c',
	'>a',
	'a',
	'a.x',
	'1.2.3 -',
	'>=01.2.3',
	'1.2.3 | 1.2.4',
	'1.2.3-',
	'>=1.2.3,<2',
]

fn test_satisfies() {
	for case in c_cases {
		r := semver.parse_range(case.range)!
		for text in case.yes {
			v := semver.parse(text)!
			assert r.satisfies(&v), '`${text}` is in `${case.range}`'
			v.free()
		}
		for text in case.no {
			v := semver.parse(text)!
			assert !r.satisfies(&v), '`${text}` is not in `${case.range}`'
			v.free()
		}
		r.free()
	}
}

fn test_invalid() {
	for input in c_invalid {
		semver.parse_range(input) or { continue }
		assert false, input
	}
	semver.parse_range('>=1.2.3,<2') or {
		assert err.msg() == 'semver: invalid range `>=1.2.3,<2`, unexpected character at offset 7'
	}
	semver.parse_range('a - c') or {
		assert err.msg() == 'semver: invalid range `a - c`, expected a number at offset 0'
	}
}

fn test_version_satisfies() {
	v := semver.version(1, 3, 0)
	assert v.satisfies('^1.2')!
	assert !v.satisfies('~1.2')!
	v.satisfies('>=a') or {
		assert err.msg() == 'semver: invalid range `>=a`, expected a number at offset 2'
		return
	}
	assert false
}
