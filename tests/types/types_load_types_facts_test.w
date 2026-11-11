$test {
	backends: c, jit // TODO: too slow for the VM
}

$load './types_test_helpers.w'

c_scope_search_woo :: '${w.c_main_fn_scope}.woo'

c_loaded_code_path :: '${@code.dir}/../parser/loaded.w'

c_test_code_1 :: '
\$load r\'${c_loaded_code_path}\'

fn main() {
  msg :: loaded()
}
'

c_test_code_2 :: '
fn main() {
  \$load r\'${c_loaded_code_path}\'
  msg :: loaded()
}'

c_test_code_3 :: '
\$load r\'${c_loaded_code_path}\'
msg :: loaded()'

c_test_code_4 :: '
fn woo() string {
  \$load r\'${c_loaded_code_path}\'
  return loaded()
}

fn main() {
  msg :: woo()
}'

fn test_load_types() {
	expect_types(c_test_code_1, [
		TypeCheck{scope_id: w.c_main_fn_scope_id, ident: 'loaded', expected_kind: .fn_obj, expected_type_ident: 'fn () string', expected_decl_scope_id: w.c_main_fn_scope, expected_type_desc: 'fn () string'},
		TypeCheck{scope_id: w.c_main_fn_scope_id, ident: 'msg', expected_type_ident: 'string', expected_hints: .const, expected_decl_scope_id: w.c_main_fn_scope_id},
	])
	expect_types(c_test_code_2, [
		TypeCheck{scope_id: w.c_main_fn_scope_id, ident: 'loaded', expected_kind: .fn_obj, expected_type_ident: 'fn () string', expected_decl_scope_id: w.c_main_fn_scope_id, expected_type_desc: 'fn () string'},
		TypeCheck{scope_id: w.c_main_fn_scope_id, ident: 'msg', expected_type_ident: 'string', expected_hints: .const, expected_decl_scope_id: w.c_main_fn_scope_id},
	])
	expect_types(c_test_code_3, [
		TypeCheck{scope_id: w.c_main_fn_scope_id, ident: 'loaded', expected_kind: .fn_obj, expected_type_ident: 'fn () string', expected_decl_scope_id: w.c_main_fn_scope, expected_type_desc: 'fn () string'},
		TypeCheck{scope_id: w.c_main_fn_scope_id, ident: 'msg', expected_type_ident: 'string', expected_hints: .const, expected_decl_scope_id: w.c_main_fn_scope},
	])
	expect_types(c_test_code_4, [
		TypeCheck{scope_id: c_scope_search_woo, ident: 'loaded', expected_kind: .fn_obj, expected_type_ident: 'fn () string', expected_decl_scope_id: c_scope_search_woo, expected_type_desc: 'fn () string'},
		TypeCheck{scope_id: w.c_main_fn_scope_id, ident: 'msg', expected_type_ident: 'string', expected_hints: .const, expected_decl_scope_id: w.c_main_fn_scope_id},
	])
}
