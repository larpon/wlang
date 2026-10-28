// w:fmt off
fn f(p &void) {
	x := $to.<void>(p)
	println('${x}')
}

fn main() {
	n := 1
	f(&n)
}
