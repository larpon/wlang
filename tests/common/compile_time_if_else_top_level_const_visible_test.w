// Top-level const declared inside `$if` branches must remain visible to
// the surrounding scope after the branch is selected.
$if @os.linux {
	greeting :: 'hello-linux'
} $else {
	greeting :: 'hello-other'
}

fn test_top_level_const_visible() {
	println(greeting)
	assert greeting == 'hello-linux'
}
