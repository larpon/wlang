tl_a :: tl_b
tl_b :: tl_c
tl_c :: 42

fn test_top_level_reverse_order_var_ref_chain_resolves_all() {
	assert $typeof(tl_a).name == 'int'
	assert $typeof(tl_b).name == 'int'
	assert $typeof(tl_c).name == 'int'
	assert tl_a + tl_b + tl_c == 126
}
