import w.asserts
import w
import w.types

const scope_search = w.c_global_ident + '.' + w.c_main_fn_ident
const scope_defined = w.c_global_ident + '.' + w.c_main_fn_ident

fn test_string_type() {
	code_and_expected := {
		'a :: "a"':                   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.String{}),
		]
		'a :string: "a"':             [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.String{}),
		]
		'a :: \'a\'; b :: "b"':       [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.String{}),
			asserts.make_var_type_check(scope_search, 'b', scope_defined, types.String{}),
		]
		'ab :: "\${\'a\'}\${\'b\'}"': [
			asserts.make_var_type_check(scope_search, 'ab', scope_defined, types.String{},
				hints: .const
			),
		]
		r'lit :: "\${x}"':            [
			asserts.make_var_type_check(scope_search, 'lit', scope_defined, types.String{}),
		]
	}
	asserts.expect_types(code_and_expected)!
}
