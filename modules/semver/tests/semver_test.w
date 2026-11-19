// Parts and some tests ported from V's module see modules/semver/LICENSE.md
$import semver

c_valid :: [
	'0.0.0',
	'1.2.4',
	'1.2.4-prerelease-1',
	'1.2.4+20191231',
	'1.2.4-prerelease-1+20191231',
	'1.2.4+20191231-prerelease-1',
	'1.0.0-alpha.1.0a.x-y',
	'1.0.0+001.007',
	'4294967295.0.0',
]

c_invalid :: [
	'',
	'a.b.c',
	'1.2',
	'1.2.x',
	'1.2.3.4',
	'1..3',
	'1.2.',
	'01.2.3',
	'1.02.3',
	'v1.2.3',
	' 1.2.3',
	'1.2.3-',
	'1.2.3+',
	'1.2.3-a..b',
	'1.2.3-01',
	'1.2.3-alpha@',
	'1.2.3+meta%',
	'4294967296.0.0',
]

// in order of precedence, from https://semver.org
c_ordered :: [
	'1.0.0-alpha',
	'1.0.0-alpha.1',
	'1.0.0-alpha.beta',
	'1.0.0-beta',
	'1.0.0-beta.2',
	'1.0.0-beta.11',
	'1.0.0-rc.1',
	'1.0.0',
	'1.0.1',
	'1.1.0',
	'2.0.0',
]

c_coerced :: #{
	// input to coerced version
	'1': '1.0.0'
	'1.2': '1.2.0'
	'1.2.0.4': '1.2.0'
	'1-alpha': '1.0.0-alpha'
	'1+meta': '1.0.0+meta'
	'1-alpha+meta': '1.0.0-alpha+meta'
	'v01.002.3': '1.2.3'
	'1.8.0_392': '1.8.0'
	'17.0.2+8': '17.0.2+8'
	'34.0.0-rc1': '34.0.0-rc1'
	'1.2.3-01': '1.2.3'
	'openjdk 21.0.1 2023-10-17': '21.0.1'
	'1.2.x': '1.2.0'
}

fn test_parse() {
	for input in c_valid {
		v := semver.parse(input)!
		text := v.str()
		assert text == input
		context.@allocator.free(text.str)
		v.free()
	}
	v := semver.parse('1.2.4-rc.1+build.5')!
	assert v.major == 1
	assert v.minor == 2
	assert v.patch == 4
	assert v.prerelease == 'rc.1'
	assert v.metadata == 'build.5'
	v.free()
}

fn test_invalid() {
	for input in c_invalid {
		assert !semver.is_valid(input), input
		semver.parse(input) or { continue }
		assert false, input
	}
}

fn test_errors() {
	semver.parse('1.02.3') or {
		assert err.msg() == 'semver: invalid version `1.02.3`, number at offset 2 has a leading zero'
	}
	semver.parse('1.2') or {
		assert err.msg() == 'semver: invalid version `1.2`, expected `.` at offset 3'
	}
	semver.parse('1.2.3-a..b') or {
		assert err.msg() == 'semver: invalid version `1.2.3-a..b`, empty identifier at offset 8'
	}
	semver.parse('1.2.3 ') or {
		assert err.msg() == 'semver: invalid version `1.2.3 `, unexpected character at offset 5'
	}
	semver.coerce('version') or {
		assert err.msg() == 'semver: no version in `version`'
	}
}

fn test_precedence() {
	for i in 0..c_ordered.len {
		for j in 0..c_ordered.len {
			a := semver.parse(c_ordered[i])!
			b := semver.parse(c_ordered[j])!
			assert semver.compare(&a, &b) == if i < j { -1 } else if i > j { 1 } else { 0 }
			assert (a < b) == (i < j)
			assert (a <= b) == (i <= j)
			assert (a > b) == (i > j)
			assert (a >= b) == (i >= j)
			assert (a == b) == (i == j)
			assert (a != b) == (i != j)
			a.free()
			b.free()
		}
	}
}

fn test_metadata_is_ignored_by_precedence() {
	a := semver.parse('1.0.0+20191231')!
	b := semver.parse('1.0.0+20200101')!
	assert a == b
	assert a == semver.version(1, 0, 0)
	a.free()
	b.free()
}

fn test_coerce() {
	for input, expected in c_coerced {
		v := semver.coerce(input)!
		text := v.str()
		assert text == expected, input
		context.@allocator.free(text.str)
		v.free()
	}
}

fn test_increment() {
	v := semver.version(1, 2, 3)
	assert v.increment(.major)! == semver.version(2, 0, 0)
	assert v.increment(.minor)! == semver.version(1, 3, 0)
	assert v.increment(.patch)! == semver.version(1, 2, 4)
	pre := semver.parse('1.2.3-beta+build')!
	patch := pre.increment(.patch)!
	assert patch == semver.version(1, 2, 3)
	assert patch.prerelease == ''
	assert patch.metadata == ''
	assert pre.increment(.minor)! == semver.version(1, 3, 0)
	pre.free()
	minor_pre := semver.parse('1.2.0-rc.1')!
	assert minor_pre.increment(.minor)! == semver.version(1, 2, 0)
	assert minor_pre.increment(.major)! == semver.version(2, 0, 0)
	minor_pre.free()
	semver.version(4294967295, 0, 0).increment(.major) or {
		assert err.msg() == 'semver: 4294967295 is the largest version number'
		return
	}
	assert false
}

fn test_clone_and_free() {
	v := semver.parse('1.2.3-rc.1+b')!
	copy := v.clone(context.temp_allocator)
	v.free()
	assert v.prerelease == ''
	assert copy.prerelease == 'rc.1'
	assert copy.metadata == 'b'
}
