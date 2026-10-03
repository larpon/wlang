// Top-level alias declared inside `$if` branches must remain visible to the
// surrounding scope after the branch is selected.
$if @os.linux {
	alias MyInt = int
} $else {
	alias MyInt = i64
}

fn test_compile_time_if_else_top_level_alias_visible() {
	x :: MyInt(42)
	println(x)
	assert x == 42
}
