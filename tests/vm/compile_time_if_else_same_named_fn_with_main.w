// Same-named fn declared in alternative `$if` branches at top level.
// The surviving branch's decl is lifted into the surrounding scope so `fn main`
// can resolve it.
$if @os.windows {
	fn pick() int {
		return 1
	}
} $else {
	fn pick() int {
		return 42
	}
}

fn main() {
	v := pick()
	println(v)
	assert v == 42
}
