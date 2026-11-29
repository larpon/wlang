// w:fmt off
x :: $if !@d.w_never_defined {
	a := 1
	'abc'
} $else {
	'b'
}
fn main() {
	println(x)
}
