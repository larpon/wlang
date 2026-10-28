// w:fmt off
fn f(p &void) int {
	return $to.<4>(p)
}

fn main() {
	n := 1
	println(f(&n))
}
