tl_a :: tl_b
tl_b :: tl_c
tl_c :: 42

fn test_top_level_reverse_order_var_ref_chain() {
	assert tl_a == 42
	assert tl_b == 42
	assert tl_c == 42
	println(tl_a + tl_b + tl_c)
}
