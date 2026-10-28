// w:fmt off
fn f(a $T) int {
	$if foo {
		return 1
	}
	return 2
}
fn main() {
	println('${f(1)}')
}
