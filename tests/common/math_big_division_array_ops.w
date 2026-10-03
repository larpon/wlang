$load '../../modules/math/big/big.w'

$import rand

fn test_divide_digit_array_03() {
	a := [u64(0), 4]
	b := [u64(0), 1]
	q := []u64{len: a.len - b.len + 1}
	r := []u64{len: a.len}

	divide_digit_array(a, b, q, r)
	assert q == [u64(4)]
	assert r == []u64{len: 0}
}

fn test_divide_digit_array_04() {
	a := [u64(2), 4]
	b := [u64(0), 1]
	q := []u64{len: a.len - b.len + 1}
	r := []u64{len: a.len}

	divide_digit_array(a, b, q, r)
	assert q == [u64(4)]
	assert r == [u64(2)]
}

fn test_divide_digit_array_05() {
	a := [u64(2), 4, 5]
	b := [u64(0), 1]
	q := []u64{len: a.len - b.len + 1}
	r := []u64{len: a.len}

	divide_digit_array(a, b, q, r)
	assert q == [u64(4), 5]
	assert r == [u64(2)]
}

fn test_divide_digit_array_06() {
	a := [u64(2), 4, 5, 3]
	b := [u64(0), 0x8000]
	q := []u64{len: a.len - b.len + 1}
	r := []u64{len: a.len}

	divide_digit_array(a, b, q, r)
	assert q == [u64(0xa000_00000000), 0x6000_00000000]
	assert r == [u64(2), 4]
}

fn test_many_divisions() {
	for _ in 0..100 {
		a := random_number(30)
		b := random_number(30)
		// NOTE: W has no arithmetic operator methods, `a.mul(b)`, `c.div(a)` and `.plus(r)` are V's `a * b`, `c / a` and `+ r`
		c := a.mul(b)
		assert c.div(a) == b
		assert c.div(b) == a
		qr := a.div_mod(b)
		q := qr.quotient
		r := qr.remainder
		assert (q.mul(b)).plus(r) == a
	}
}

fn random_number(length int) Integer {
	numbers := '0123456789'
	stri := ''
	for _ in 0..length {
		i := rand.intn(10) or { 0 }
		nr := numbers[i]
		// NOTE: W has no `+` for strings
		stri = '${stri}${nr.ascii_str()}'
	}
	res := integer_from_string(stri) or { panic(err.msg()) }
	return res
}

// NOTE: W has no test runner for `.w` files yet, `main` calls the tests in order
fn main() {
	test_divide_digit_array_03()
	test_divide_digit_array_04()
	test_divide_digit_array_05()
	test_divide_digit_array_06()
	test_many_divisions()
}
