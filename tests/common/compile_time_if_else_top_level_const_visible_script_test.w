// Script-mode form of `compile_time_if_else_top_level_const_visible_test.w`.
expected :: $if @os.linux { 'hello-linux' } $else { 'hello-other' }

$if @os.linux {
	greeting :: 'hello-linux'
} $else {
	greeting :: 'hello-other'
}

println(greeting)
assert greeting == expected
