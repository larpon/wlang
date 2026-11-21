struct Flags {
	signed   bool
	register int
	volatile f64 = 1.5
	stdin    string
	stdout   int
	stderr   int
}

fn test_c_keyword_as_field_name() {
	f :: Flags{signed: true, register: 7, stdin: 'in', stdout: 1, stderr: 2}
	assert f.signed == true
	assert f.register == 7
	assert f.volatile == 1.5
	assert f.stdin == 'in'
	assert f.stdout + f.stderr == 3
	println(f.signed)
	println(f.register)
	println(f.volatile)
}
