// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
struct User {
	name string
}

fn parse_count(ok bool) !int {
	if ok {
		return 42
	}
	return error('bad count', code: 1)
}

fn find_user(present bool) ?User {
	if present {
		return User{name: 'Amy'}
	}
	return none
}

fn wrap() !int {
	n := parse_count(true)!
	return n + 1
}

fn main() {
	n := wrap() or {
		eprintln(err.msg())
		err.code
	}
	assert n == 43

	bad := parse_count(false) or {
		assert err.msg() == 'bad count'
		err.code
	}
	assert bad == 1

	if u := find_user(true) {
		assert u.name == 'Amy'
		println(u.name)
	}

	if _ := find_user(false) {
		assert false
	} else {
		println('no user')
	}

	println('done')
}
