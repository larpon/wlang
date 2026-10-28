// w:fmt off
enum Color { red green }

struct Pt {
	x int
	y int
}

calls := 0

fn next() int {
	calls++
	return calls
}

fn foo(c Color) {
	n := u8(5)
	assert n == 5
	assert c == .red
	assert [next(), 2] == [1, 2]
	println('calls ${calls}')
	assert Pt{x: next(), y: 1} == Pt{x: 2, y: 1}
	println('calls ${calls}')
	assert next() == 99, 'next is ${calls}'
}

fn main() {
	foo(.red)
}
