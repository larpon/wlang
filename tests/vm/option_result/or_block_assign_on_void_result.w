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

fn many_in_one_frame() {
	a := 0
	may_fail(false) or { a = 1 }
	b := 0
	may_fail(false) or { b = 2 }
	c := 0
	may_fail(false) or { c = 3 }
	d := 0
	may_fail(false) or { d = 4 }
	e := 0
	may_fail(false) or { e = 5 }
	assert a == 1
	assert b == 2
	assert c == 3
	assert d == 4
	assert e == 5
}

fn empty_and_looped() {
	kept := 42
	may_fail(false) or {	}
	assert kept == 42

	n := 0
	for _ in 0..5 {
		may_fail(false) or { n = n + 1 }
	}
	assert n == 5

	m := 0
	may_fail(false) or {
		may_fail(false) or { m = 9 }
	}
	assert m == 9
}

fn main() {
	assigns_local()
	assigns_twice()
	assigns_field()
	assigns_from_err()
	many_in_one_frame()
	empty_and_looped()
}
