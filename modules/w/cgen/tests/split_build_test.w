$import w.cgen

fn test_tcc_build_is_split_if_parallel() {
	assert cgen.is_split_build('tcc', false, true, context.temp_allocator)
}

fn test_no_parallel_build_is_not_split() {
	assert !cgen.is_split_build('tcc', false, false, context.temp_allocator)
}

fn test_prod_build_is_not_split() {
	assert !cgen.is_split_build('tcc', true, true, context.temp_allocator)
}
