$code 'fn merged_line() int {
	at :: @code.line
	return at
}

merged :: $run merged_line()
'

fn test_comptime_run_uses_const_from_loaded_file() {
	// `$code` source is input like everything else so `line` should be the `@code.line`...
	assert merged == 2
}
