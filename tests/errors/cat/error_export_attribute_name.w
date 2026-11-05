@[export: 'not a c name']
fn add(x int, y int) int {
	return x + y
}

fn main() {
	println(add(1, 2))
}
