// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.test.build

// programs utilizing `$run`/`$if`/`$modify` that should compile with the *C* comptime backend without falling back to VM comptime backend.
c_no_fallback_files :: [57]string{
	'common/compile_time_assert_run_const_in_main_test.w',
	'common/compile_time_const_as_arg_with_main_test.w',
	'common/compile_time_expr_run_inside_main_test.w',
	'common/compile_time_expr_run_outside_main_test.w',
	'common/compile_time_expr_run_with_runtime_decl_test.w',
	'common/compile_time_expr_run_with_runtime_decl_top_level_test.w',
	'common/compile_time_if_else_if_else_stmt_with_main_test.w',
	'common/compile_time_if_else_if_stmt_with_main_test.w',
	'common/compile_time_if_else_stmt_with_main_test.w',
	'common/compile_time_if_else_top_level_import_true_with_main_test.w',
	'common/compile_time_if_else_top_level_import_with_main_test.w',
	'common/compile_time_if_stmt_nested_with_main_test.w',
	'common/compile_time_if_stmt_with_main_test.w',
	'common/compile_time_if_with_const_sized_fixed_arrays_test.w',
	'common/comptime_const_use_in_run_fn_expr_test.w',
	'common/comptime_if_c_backend_test_mode_test.w',
	'common/comptime_if_struct_string_inter_in_fn_test.w',
	'common/comptime_import_run_expr_script_test.w',
	'common/comptime_merged_const_fixed_array_len_test.w',
	'common/comptime_modify_baked_poly_type_arg_test.w',
	'common/comptime_modify_fn_with_string_inter_test.w',
	'common/comptime_run_alias_field_test.w',
	'common/comptime_run_enum_cast_test.w',
	'common/comptime_run_fixed_array_test.w',
	'common/comptime_run_fn_with_comptime_if_test.w',
	'common/comptime_run_fn_with_defer_test.w',
	'common/comptime_run_fn_with_println_test.w',
	'common/comptime_run_in_full_program_test.w',
	'common/comptime_run_module_fn_with_defer_test.w',
	'common/comptime_run_module_heap_alloc_test.w',
	// 'common/comptime_run_reach.w', // C backend isses with struct comparisons (see `comptime_needs_cmp`)
	'common/comptime_run_reach_skips_unreachable_test.w',
	'common/comptime_run_reads_loaded_global_test.w',
	'common/comptime_run_return_types_test.w',
	'common/comptime_run_string_inter_containers_test.w',
	'common/comptime_run_string_inter_int_array_field_test.w',
	'common/comptime_run_string_interpolate_struct_test.w',
	'common/comptime_run_type_declared_after_use_test.w',
	'common/comptime_run_types_declared_after_use_test.w',
	'common/comptime_run_uses_const_from_loaded_file_test.w',
	'common/decl_order_comptime_run_test.w',
	'common/decl_order_mixed_test.w',
	'common/fixed_array_in_struct_fields_test.w',
	'common/fixed_array_method_size_from_comptime_run_test.w',
	'common/fixed_array_size_from_comptime_run_script_test.w',
	'common/for_in_range_comptime_value_script_test.w',
	'common/import_dotted_module_path_in_module_test.w',
	'common/method_declared_after_use_test.w',
	'common/poly_fn_templates_test.w',
	'cmd/wlang/programs/compile_time_run_const.w',
	'cmd/wlang/programs/compile_time_run_decl.w',
	'cmd/wlang/programs/comptime_run_array_push.w',
	'cmd/wlang/programs/comptime_run_context_allocator.w',
	'cmd/wlang/programs/comptime_run_heap_struct.w',
	'cmd/wlang/programs/comptime_run_map.w',
	'cmd/wlang/programs/comptime_run_os_execute.w',
	'cmd/wlang/programs/comptime_run_params_struct.w',
	'cmd/wlang/programs/struct_init_default_values.w',
}

fn test_comptime_c_backend_no_vm_fallback() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_comptime_c_backend_test', allocator: a) or { panic(err.msg()) }
	tests_path := os.real_path(os.join_path(os.dir(@w.modules, a), 'tests', a), a)
	errs := []string{@allocator: a}
	for file in c_no_fallback_files {
		path := os.join_path(tests_path, file, a)
		assert os.is_file(path, a), '${file} is missing'
		res := os.execute('"${w_bin}" -b c run "${path}" 2>&1'@(a), a)
		if res.exit_code != 0 {
			errs << '${file}: exit code ${res.exit_code}\n${res.output}'@(a)
			continue
		}
		if res.output.contains('falling back to VM comptime backend') {
			errs << '${file}: the C comptime backend fell back to the VM:\n${res.output}'@(a)
			continue
		}
		eprintln('[OK] ${file}'@(a))
	}
	assert errs.len == 0, errs.join('\n', a)
}

c_comptime_backend_choice_source :: '\$import os\n\nfirst_pid :: \$run os.getpid()\nsecond_pid :: \$run os.getpid()\n\nfn main() {\n\tprintln(if first_pid == second_pid { \'in process\' } else { \'own process\' })\n}\n'

fn test_comptime_backend_choice() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_comptime_c_backend_test', allocator: a) or { panic(err.msg()) }
	src := os.join_path(os.w_tmp_dir(a), 'comptime_backend_choice_${os.getpid()}.w'@(a), a)
	os.write_file(src, c_comptime_backend_choice_source, a) or { panic(err.msg()) }
	defer {
		os.rm(src, a) or {}
	}

	// the C comptime backend runs each `$run` as its own program. The VM and the `jit` backend run them in process.
	expected := #{
		'-b c': 'own process'
		'-b c -comptime-backend c': 'own process'
		'-b c -comptime-backend vm': 'in process'
		'-b c -comptime-backend jit': 'in process'
		'-b vm': 'in process'
		'-b vm -comptime-backend c': 'own process'
		'-b vm -comptime-backend vm': 'in process'
		'-b vm -comptime-backend jit': 'in process'
		'-b jit': 'in process'
		'-b jit -comptime-backend c': 'own process'
		'-b jit -comptime-backend vm': 'in process'
	}
	for flags, backend in expected {
		res := os.execute('"${w_bin}" ${flags} run "${src}" 2>&1'@(a), a)
		assert res.exit_code == 0, '${flags}: ${res.output}'
		assert res.output.trim_space(a) == backend, '${flags}: ${res.output}'
	}
}
