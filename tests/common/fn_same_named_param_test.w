pub enum Kind {
	a
	b
}

pub struct Probe {
	hits int
}

pub fn (p &Probe) expect(expect Kind) bool {
	return expect == .a
}

fn expect(expect Kind) bool {
	return expect == .b
}

fn amount(amount int) int {
	return amount * 2
}

fn test_fn_same_named_param() {
	p := Probe{}
	assert p.expect(.a)
	assert !p.expect(.b)
	assert expect(.b)
	assert !expect(.a)
	assert amount(21) == 42
	println('ok')
}
