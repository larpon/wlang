// w:fmt off
fn f(p &void) int {
	return $to(p)
}

fn main() {
	n := 1
	println(f(&n))
}
