// Top-level enum declared inside `$if` branches must remain visible to the
// surrounding scope after the branch is selected.
$if @os.linux {
	enum Color {
		red
		green
		blue
	}
} $else {
	enum Color {
		red
		green
	}
}

fn test_compile_time_if_else_top_level_enum_visible() {
	c := Color.green
	println(c)
}
