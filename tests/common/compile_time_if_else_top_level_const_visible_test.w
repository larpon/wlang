// Top-level const declared inside `$if` branches must remain visible to
// the surrounding scope after the branch is selected.
expected :: $if @os.linux { 'hello-linux' } $else { 'hello-other' }

$if @os.linux {
	greeting :: 'hello-linux'
} $else {
	greeting :: 'hello-other'
}

fn test_top_level_const_visible() {
	println(greeting)
	assert greeting == expected
}
