// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import w.build

const c_tests_path = os.real_path(os.join_path(@VMODROOT, 'tests'))

// programs utilizing `$run`/`$if`/`$modify` that should compile with the *C* comptime backend without falling back to VM comptime backend.
const c_no_fallback_files = [
	'common/compile_time_assert_run_const_in_main.w',
	'common/compile_time_const_as_arg_with_main.w',
	'common/compile_time_expr_run_inside_main.w',
	'common/compile_time_expr_run_outside_main.w',
	'common/compile_time_expr_run_with_runtime_decl.w',
	'common/compile_time_expr_run_with_runtime_decl_top_level.w',
	'common/compile_time_if_else_if_else_stmt_with_main_test.w',
	'common/compile_time_if_else_if_stmt_with_main_test.w',
	'common/compile_time_if_else_stmt_with_main_test.w',
	'common/compile_time_if_else_top_level_import_true_with_main_test.w',
	'common/compile_time_if_else_top_level_import_with_main_test.w',
	'common/compile_time_if_stmt_nested_with_main_test.w',
	'common/compile_time_if_stmt_with_main_test.w',
	'common/compile_time_if_with_const_sized_fixed_arrays.w',
	'common/comptime_const_use_in_run_fn_expr.w',
	'common/comptime_if_c_backend_test_mode_test.w',
	'common/comptime_if_struct_string_inter_in_fn_test.w',
	'common/comptime_import_run_expr_script_test.w',
	'common/comptime_merged_const_fixed_array_len.w',
	'common/comptime_modify_baked_poly_type_arg.w',
	'common/comptime_modify_fn_with_string_inter.w',
	'common/comptime_run_alias_field_test.w',
	'common/comptime_run_enum_cast.w',
	'common/comptime_run_fixed_array.w',
	'common/comptime_run_fn_with_comptime_if.w',
	'common/comptime_run_fn_with_defer.w',
	'common/comptime_run_fn_with_println_test.w',
	'common/comptime_run_in_full_program.w',
	'common/comptime_run_module_fn_with_defer.w',
	'common/comptime_run_module_heap_alloc.w',
	// 'common/comptime_run_reach.w', // C backend isses with struct comparisons (see `comptime_needs_cmp`)
	'common/comptime_run_reach_skips_unreachable.w',
	'common/comptime_run_reads_loaded_global.w',
	'common/comptime_run_return_types.w',
	'common/comptime_run_string_inter_containers.w',
	'common/comptime_run_string_inter_int_array_field.w',
	'common/comptime_run_string_interpolate_struct.w',
	'common/comptime_run_type_declared_after_use_test.w',
	'common/comptime_run_types_declared_after_use_test.w',
	'common/comptime_run_uses_const_from_loaded_file.w',
	'common/decl_order_comptime_run.w',
	'common/decl_order_mixed.w',
	'common/fixed_array_in_struct_fields.w',
	'common/fixed_array_method_size_from_comptime_run.w',
	'common/fixed_array_size_from_comptime_run_script_test.w',
	'common/for_in_range_comptime_value_script_test.w',
	'common/import_dotted_module_path_in_module.w',
	'common/method_declared_after_use_test.w',
	'common/poly_fn_templates.w',
	'cmd/wlang/programs/compile_time_run_const.w',
	'cmd/wlang/programs/compile_time_run_decl.w',
	'cmd/wlang/programs/comptime_run_array_push.w',
	'cmd/wlang/programs/comptime_run_context_allocator.w',
	'cmd/wlang/programs/comptime_run_heap_struct.w',
	'cmd/wlang/programs/comptime_run_map.w',
	'cmd/wlang/programs/comptime_run_os_execute.w',
	'cmd/wlang/programs/comptime_run_params_struct.w',
	'cmd/wlang/programs/struct_init_default_values.w',
]

fn test_comptime_c_backend_no_vm_fallback() {
	w_bin := build.w(name: 'w_for_comptime_c_backend_test') or { panic(err) }
	mut errs := []string{}
	for file in c_no_fallback_files {
		path := os.join_path(c_tests_path, file)
		assert os.is_file(path), '${file} is missing'
		res := os.execute('"${w_bin}" -b c run "${path}" 2>&1')
		if res.exit_code != 0 {
			errs << '${file}: exit code ${res.exit_code}\n${res.output}'
			continue
		}
		if res.output.contains('falling back to VM comptime backend') {
			errs << '${file}: the C comptime backend fell back to the VM:\n${res.output}'
			continue
		}
		eprintln('[OK] ${file}')
	}
	assert errs.len == 0, errs.join('\n')
}
