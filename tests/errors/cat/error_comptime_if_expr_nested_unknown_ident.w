// w:fmt off
x :: $if @os.linux {
	$if foo { 1 } $else { 2 }
} $else {
	3
}
fn main() {
	println('${x}')
}
