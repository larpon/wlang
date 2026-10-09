fn get() !&void {
	x := 2
	return x
}

fn main() {
	p := get() or { panic(err.msg()) }
	println(p == nil)
}
