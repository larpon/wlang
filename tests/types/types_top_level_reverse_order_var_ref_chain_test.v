import w as _
import w.asserts
import w.types

const scope_top_level = 'global.main'

const test_code_chain = '
tl_a :: tl_b
tl_b :: tl_c
tl_c :: 42

fn main() {
  println(tl_a + tl_b + tl_c)
}
'

fn test_top_level_reverse_order_var_ref_chain_resolves_all() {
	int_type := types.Type(types.primitive(.int))

	code_and_expected := {
		'${test_code_chain}': [
			asserts.make_var_type_check(scope_top_level, 'tl_a', scope_top_level, int_type,
				hints: .const
			),
			asserts.make_var_type_check(scope_top_level, 'tl_b', scope_top_level, int_type,
				hints: .const
			),
			asserts.make_var_type_check(scope_top_level, 'tl_c', scope_top_level, int_type),
		]
	}
	asserts.expect_types(code_and_expected)!
}
