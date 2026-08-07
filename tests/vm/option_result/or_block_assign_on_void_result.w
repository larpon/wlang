struct Flag {
	hit int
}

fn may_fail(ok bool) ! {
	if !ok {
		return error('nope')
	}
}

fn assigns_local() {
	handled := false
	may_fail(false) or { handled = true }
	assert handled

	untouched := true
	may_fail(true) or { untouched = false }
	assert untouched
}

fn assigns_twice() {
	n := 0
	may_fail(false) or {
		n = n + 1
		n = n + 10
	}
	assert n == 11
}

fn assigns_field() {
	f := Flag{
		hit: 0
	}
	may_fail(false) or { f.hit = 7 }
	assert f.hit == 7
}

fn assigns_from_err() {
	code := -1
	may_fail(false) or { code = err.code }
	assert code == 0

	msg := ''
	may_fail(false) or { msg = err.msg() }
	assert msg == 'nope'
}

fn main() {
	assigns_local()
	assigns_twice()
	assigns_field()
	assigns_from_err()
}
