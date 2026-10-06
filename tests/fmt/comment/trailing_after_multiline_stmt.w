// w:fmt off
struct Point {
	x int
	y int
}

c_names :: [9]string{'aaaaaaaaaaaa', 'bbbbbbbbbbbbbb', 'cccccccccc', 'dddddddddd', 'eeeeeeeeeee', 'ffffffffffff', 'gggggggg', 'hhhhhhhhhh', 'iiiiiiiiii'} // names

fn add(a int, b int) int {
	return a +
		b // sum
}

fn main() {
	p := Point{
		x: 1
		y: 2
	} // point
	n := add(1,
		2) // call
	println(add(p.x,
		n)) // print
	assert n ==
		3 // check
	arr := [
		1,
		2,
	] // array
	println(arr)
	println(c_names[0])
}
