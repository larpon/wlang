import os
import w
import w.asserts
import w.types

const scope_search_main = w.c_main_fn_scope_id
const scope_search_woo = w.c_main_fn_scope + '.woo'

const scope_defined_in_main = w.c_main_fn_scope
const scope_defined_inside_main = w.c_main_fn_scope_id

// module_path :=

const loaded_code_path = os.join_path(@VMODROOT, 'tests', 'parser', 'loaded.w')

const test_code_1 = '
\$load \'${loaded_code_path}\'

fn main() {
  msg :: loaded()
}
'

const test_code_2 = '
fn main() {
  \$load \'${loaded_code_path}\'
  msg :: loaded()
}'

const test_code_3 = '
\$load \'${loaded_code_path}\'
msg :: loaded()'

const test_code_4 = '
fn woo() string {
  \$load \'${loaded_code_path}\'
  return loaded()
}

fn main() {
  msg :: woo()
}'

fn test_load_types() {
	type_string := types.String{}

	type_fn := types.FnType{
		return_type: types.opt_type(type_string)
	}

	code_and_expected := {
		'${test_code_1}': [
			asserts.make_type_check(scope_search_main, 'loaded', scope_defined_in_main,
				type_fn),
			asserts.make_var_type_check(scope_search_main, 'msg', scope_defined_inside_main,
				type_string, hints: .const),
		]
		'${test_code_2}': [
			asserts.make_type_check(scope_search_main, 'loaded', scope_defined_inside_main,
				type_fn),
			asserts.make_var_type_check(scope_search_main, 'msg', scope_defined_inside_main,
				type_string, hints: .const),
		]
		'${test_code_3}': [
			asserts.make_type_check(scope_search_main, 'loaded', scope_defined_in_main,
				type_fn),
			asserts.make_var_type_check(scope_search_main, 'msg', scope_defined_in_main,
				type_string, hints: .const),
		]
		'${test_code_4}': [
			asserts.make_type_check(scope_search_woo, 'loaded', scope_search_woo, type_fn),
			asserts.make_var_type_check(scope_search_main, 'msg', scope_defined_inside_main,
				type_string, hints: .const),
		]
	}
	asserts.expect_types(code_and_expected)!
}
