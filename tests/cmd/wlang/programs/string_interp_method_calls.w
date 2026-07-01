struct Point {
	x int
	y int
}

fn main() {
	n := 7
	p := Point{x: 1, y: 2}
	println('n: ${n.str()} hex: ${u16(4095).hex()}')
	println('p: ${p.str()}')
}
