fn f() !int {
	err := 'oops'
	return err
}

fn main() {
	println(f() or { 0 })
}
