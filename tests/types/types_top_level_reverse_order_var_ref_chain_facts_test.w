$test {
	backends: c, jit // TODO: too slow for the VM
}

$load './types_test_helpers.w'

c_test_code_chain :: '
tl_a :: tl_b
tl_b :: tl_c
tl_c :: 42

fn main() {
  println(tl_a + tl_b + tl_c)
}
'

fn test_top_level_reverse_order_var_ref_chain_resolves_all() {
	expect_types(c_test_code_chain, [
		TypeCheck{ident: 'tl_a', expected_type_ident: 'int', expected_hints: .const},
		TypeCheck{ident: 'tl_b', expected_type_ident: 'int', expected_hints: .const},
		TypeCheck{ident: 'tl_c', expected_type_ident: 'int'},
	])
}
