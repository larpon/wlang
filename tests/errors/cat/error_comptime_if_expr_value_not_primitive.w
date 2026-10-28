// w:fmt off
x :: $if @os.linux {
	a := 1
	'abc'
} $else {
	'b'
}
fn main() {
	println(x)
}
