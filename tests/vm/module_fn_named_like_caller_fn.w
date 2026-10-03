$import './test_modules/samenamefn' as samenamefn

struct Conn {
	n int
	m int
}

fn open() Conn {
	h :: samenamefn.open(4)
	return Conn{
		n: h
	}
}

fn main() {
	c := open()
	assert c.n == 5
	println(c.n)
}
