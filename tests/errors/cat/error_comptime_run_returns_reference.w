// w:fmt off
fn g() &int {
	return nil
}
x :: $run g()
fn main() {
	println('${x}')
}
