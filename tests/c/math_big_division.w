$import math.big

d_2 :: big.integer_from_int(2)
d_4 :: big.integer_from_int(4)
d_10 :: big.integer_from_int(10)

fn test_dividing_big_numbers() {
	n := 250_000
	base := d_10.pow(u32(n - 1))
	eprintln('> n: ${n} | base.bit_len: ${base.bit_len()}')
	// NOTE: W has no arithmetic operator methods, `a.mul(b)` and `a.div(b)` are V's `a * b` and `a / b`
	a := d_4.mul(base)
	b := d_2.mul(base)
	eprintln('> a.bit_len: ${a.bit_len()} | b.bit_len: ${b.bit_len()}')
	assert a.bit_len() == 830481
	assert b.bit_len() == 830480
	c := a.div(b) // c should be 2
	eprintln('> c: ${c} | c.bit_len(): ${c.bit_len()}')
	assert c.str() == '2'
	assert c.bit_len() == 2
}

// NOTE: W has no test runner for `.w` files yet, `main` calls the tests in order
fn main() {
	test_dividing_big_numbers()
}
