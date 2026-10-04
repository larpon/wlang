fn main() {
	$if @os.windows {
		println('a')
	} $else $if foo {
		println('b')
	}
}
