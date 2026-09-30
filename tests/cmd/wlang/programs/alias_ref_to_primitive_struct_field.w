alias RefInt = &int

struct RefIntField {
	p RefInt
}

fn main() {
	h := RefIntField{p: nil}
	assert h.p == nil
	if h.p == nil {
		println('nil field')
	}
	x := 7
	h2 := RefIntField{p: &x}
	assert h2.p != nil
	if h2.p != nil {
		println('non-nil field')
	}
}
