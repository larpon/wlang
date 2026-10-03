// Same-named fn declared in alternative `$if` branches at top level.
// The surviving branch's decl is moved into the surrounding scope so `fn main`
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

fn test_compile_time_if_else_same_named_fn_with_main() {
	v := pick()
	println(v)
	assert v == 42
}
