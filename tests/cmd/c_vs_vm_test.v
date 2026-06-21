// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import runtime
import w.build

const c_num_workers = runtime.nr_cpus()

const c_project_root = os.real_path(os.join_path(@DIR, '..', '..'))

const c_tmp = os.join_path(os.temp_dir(), 'w_c_vs_vm_test')

const c_walker_dirs = [
	os.join_path(c_project_root, 'tests'),
	os.join_path(c_project_root, 'examples'),
]

// TODO: bring this list down...
const c_known_diff = [
	// cgen mangles names for identically named structs from different modules:
	'tests/vm/imported_module_struct_init_disambiguation.w',
	// cgen `str()` / char/u8 concat problems:
	'tests/cmd/w/char_addr_of_preserves_type.w',
	'tests/cmd/w/errors/if_expr_non_expr_branch.w',
	'tests/vm/array_literal_nested_index.w',
	'tests/vm/array_literal_nested_index_fn.w',
	// Other, mixed problems:
	'tests/cmd/w/enum_println.w',
	'tests/cmd/w/errors/amp_on_struct_init_in_call.w',
	'tests/cmd/w/errors/assert_non_bool.w',
	'tests/cmd/w/errors/comptime_undefined_define.w',
	'tests/cmd/w/map_pure.w',
	'tests/cmd/w/programs/array_print.w',
	'tests/cmd/w/programs/comptime_if_else_if_else_top_level_println.w',
	'tests/cmd/w/programs/comptime_println.w',
	'tests/cmd/w/programs/comptime_println_if_true.w',
	'tests/cmd/w/programs/context_propagation.w',
	'tests/cmd/w/programs/if_expr.w',
	'tests/cmd/w/scripts/alias_ref_to_primitive_nil.w',
	'tests/cmd/w/scripts/array_print.w',
	'tests/cmd/w/scripts/context_propagation.w',
	'tests/fmt/program/alias_method.w',
	'tests/fmt/program/option_result.w',
	'tests/fmt/program/small_functions.w',
	'tests/lexer/lexer_bitwise_operators_test.w',
	'tests/parser/anon_fn.w',
	'tests/parser/basic_print_expr.w',
	'tests/parser/basic_print_vars.w',
	'tests/parser/bitwise_expr.w',
	'tests/parser/c_ffi_libm.w',
	'tests/parser/compile_time_if_stmt_no_main.w',
	'tests/parser/compound_assign.w',
	'tests/parser/comptime_import_expr.w',
	'tests/parser/expected_return.w',
	'tests/parser/fn_as_var.w',
	'tests/parser/fn_with_arg_fn_type.w',
	'tests/parser/long_if_else_group_logic_stmt.w',
	'tests/parser/named_local_fn.w',
	'tests/parser/returned_local_fn.w',
	'tests/parser/struct_instance_access.w',
	'tests/parser/struct_instance_expr.w',
	'tests/vm/alias_method_on_array_int.w',
	'tests/vm/alias_method_on_array_struct.w',
	'tests/vm/alias_method_on_array_u8.w',
	'tests/vm/array_basic_push_pop.w',
	'tests/vm/array_grow_uses_creating_allocator.w',
	'tests/vm/array_in_nested_block.w',
	'tests/vm/array_length.w',
	'tests/vm/array_of_structs.w',
	'tests/vm/array_of_structs_on_heap.w',
	'tests/vm/c_ffi_libm.w',
	'tests/vm/c_ffi_libm_call_in_module.w',
	'tests/vm/c_ffi_libm_renamed_symbol.w',
	'tests/vm/compile_time_if_else_stmt_no_main.w',
	'tests/vm/compile_time_if_else_top_level_enum_visible.w',
	'tests/vm/compile_time_if_else_top_level_enum_visible_script.w',
	'tests/vm/compile_time_if_else_top_level_import_true_with_main.w',
	'tests/vm/compile_time_if_else_top_level_import_with_main.w',
	'tests/vm/compile_time_if_stmt_call_fn_with_main.w',
	'tests/vm/compile_time_if_stmt_call_fn_with_main_2.w',
	'tests/vm/compile_time_if_stmt_nested_in_fn_with_load_and_main.w',
	'tests/vm/compile_time_if_stmt_nested_top_level_with_main.w',
	'tests/vm/compile_time_if_stmt_nested_with_main.w',
	'tests/vm/compile_time_if_stmt_no_main.w',
	'tests/vm/compile_time_if_stmt_use_and_in_fn_with_load_and_main.w',
	'tests/vm/compile_time_if_stmt_with_main.w',
	'tests/vm/compound_assign_bitwise.w',
	'tests/vm/comptime_code_in_fn_call_in_main.w',
	'tests/vm/comptime_import_const_expr.w',
	'tests/vm/comptime_import_run_expr.w',
	'tests/vm/comptime_run_return_types.w',
	'tests/vm/context_allocator_excercise.w',
	'tests/vm/context_push_with_array_literal.w',
	'tests/vm/context_scoping.w',
	'tests/vm/enum/import_enum_qualified_value.w',
	'tests/vm/enum_duplicate_values.w',
	'tests/vm/enum_field_init_from_imported_enum.w',
	'tests/vm/enum_field_value_arith.w',
	'tests/vm/enum_field_value_from_other_enum_and_sibling.w',
	'tests/vm/enum_shorthand_method_call.w',
	'tests/vm/enum_shorthand_qualified_left_hand_side.w',
	'tests/vm/enum_shorthand_relmod.w',
	'tests/vm/ffi_libc_ffi_var_stdout_linux.w',
	'tests/vm/ffi_var_via_os_module.w',
	'tests/vm/heap_struct_in_array_in_loop.w',
	'tests/vm/if_expr.w',
	'tests/vm/import.w',
	'tests/vm/import_alias.w',
	'tests/vm/import_relative_aliases.w',
	'tests/vm/import_relative_aliases_inferred.w',
	'tests/vm/imported_module_enum_type.w',
	'tests/vm/imported_module_enum_type_shorthand.w',
	'tests/vm/imports.w',
	'tests/vm/int_cmp.w',
	'tests/vm/integer_literals_bases.w',
	'tests/vm/load_in_fn_call_in_main.w',
	'tests/vm/load_in_main.w',
	'tests/vm/match_expr_enum.w',
	'tests/vm/match_expr_enum_relmod.w',
	'tests/vm/match_expr_imported_enum.w',
	'tests/vm/member_chain_alias_method.w',
	'tests/vm/member_chain_group_expr_module_enum.w',
	'tests/vm/member_chain_method_as_fn_value.w',
	'tests/vm/memory_malloc.w',
	'tests/vm/memory_malloc_and_free.w',
	'tests/vm/memory_malloc_and_free_in_loop.w',
	'tests/vm/memory_malloc_and_free_in_main.w',
	'tests/vm/memory_malloc_sleep_free.w',
	'tests/vm/method_value_receiver_on_index_expr.w',
	'tests/vm/method_value_receiver_on_member_expr.w',
	'tests/vm/numeric_type_promotion.w',
	'tests/vm/numeric_type_promotion_non_pointer.w',
	'tests/vm/option_result/or_block_member_chain.w',
	'tests/vm/option_result/or_block_panic.w',
	'tests/vm/option_result/or_chain.w',
	'tests/vm/pointer_deref_triple_pointer_type_in_fn.w',
	'tests/vm/pointer_nil_assign_and_print.w',
	'tests/vm/pointer_prefix_deref_union.w',
	'tests/vm/pointer_str_methods.w',
	'tests/vm/simple_fn_decl.w',
	'tests/vm/string_various_concat_values.w',
	'tests/vm/strings_builder_content.w',
	'tests/vm/strings_builder_copy_main.w',
	'tests/vm/strings_builder_main.w',
	'tests/vm/strings_builder_script.w',
	'tests/vm/struct_instance_expr.w',
	'tests/vm/struct_instance_expr_with_pointer.w',
	'tests/vm/struct_instance_with_1_field_init_expr.w',
	'tests/vm/struct_instance_with_several_fields_init_expr.w',
	'tests/vm/struct_on_heap.w',
	'tests/vm/struct_pointer_recursion.w',
	'tests/vm/struct_pointer_recursion_deep.w',
	'tests/vm/union_decl_stmt.w',
	'tests/vm/union_field_types_f32.w',
	'tests/vm/union_field_types_i16.w',
	'tests/vm/union_field_types_int.w',
	'tests/vm/union_instance_expr.w',
	'tests/vm/union_instance_with_field_init.w',
]

fn c_skip(rel string) bool {
	base := os.base(rel)
	// TODO: some SDL examples run and then exit automatically
	return base.starts_with('error_') || rel.contains('sdl') || rel.contains('infinite')
}

struct FileJob {
	rel  string
	file string
	wbin string
}

struct FileResult {
	rel string
	err string
}

fn run_file(job FileJob) FileResult {
	vm := os.execute('${job.wbin} run ${job.file} 2>/dev/null')
	c := os.execute('${job.wbin} -b c run ${job.file} 2>/dev/null')

	safe := job.rel.replace('/', '_')
	os.write_file(os.join_path(c_tmp, '${safe}.vm.out'), vm.output) or {}
	os.write_file(os.join_path(c_tmp, '${safe}.c.out'), c.output) or {}

	if vm.output != c.output {
		return FileResult{job.rel, '${job.rel} stdout differs:\n--- VM ---\n${vm.output}\n--- C ---\n${c.output}'}
	}
	if vm.exit_code != c.exit_code {
		return FileResult{job.rel, '${job.rel} exit code differs: vm=${vm.exit_code} c=${c.exit_code}'}
	}
	return FileResult{job.rel, ''}
}

fn file_worker(jobs_ch chan FileJob, results_ch chan FileResult) {
	for {
		job := <-jobs_ch or { break }
		results_ch <- run_file(job)
	}
}

fn test_c_backend_matches_vm_on_suite() {
	w_bin := build.w(name: 'w_for_c_vs_vm_test') or {
		assert false, 'failed to build cmd/w: ${err.msg()}'
		return
	}
	if os.execute('tcc -v').exit_code != 0 && os.execute('cc --version').exit_code != 0 {
		eprintln('[c_vs_vm] no C compiler (tcc/cc) found - skipping')
		return
	}
	os.mkdir_all(c_tmp) or {}

	mut files := []string{}
	for dir in c_walker_dirs {
		files << os.walk_ext(dir, '.w')
	}
	files.sort()
	assert files.len > 0

	mut jobs := []FileJob{}
	mut known_seen := map[string]bool{}
	mut skipped := 0
	for file in files {
		rel := file[c_project_root.len + 1..]
		if c_skip(rel) {
			skipped++
			continue
		}
		if rel in c_known_diff {
			known_seen[rel] = true
			continue
		}
		jobs << FileJob{
			rel:  rel
			file: file
			wbin: w_bin
		}
	}

	mut failures := []string{}
	jobs_ch := chan FileJob{cap: jobs.len + 1}
	results_ch := chan FileResult{cap: jobs.len + 1}
	num_workers := if jobs.len < c_num_workers { jobs.len } else { c_num_workers }
	mut threads := []thread{}
	for _ in 0 .. num_workers {
		threads << spawn file_worker(jobs_ch, results_ch)
	}
	for job in jobs {
		jobs_ch <- job
	}
	jobs_ch.close()
	for _ in 0 .. jobs.len {
		res := <-results_ch
		if res.err != '' {
			failures << res.err
		}
	}
	threads.wait()

	eprintln('[c_vs_vm] compared=${jobs.len} matched=${jobs.len - failures.len} known_diff=${known_seen.len}/${c_known_diff.len} skipped=${skipped}')

	if failures.len > 0 {
		eprintln('--- VM vs C mismatches (add to c_known_diff if a real, unfixed gap) ---')
		for f in failures {
			eprintln(f)
		}
	}
	assert failures.len == 0, '${failures.len} program(s) differ between VM and C (see above)'
	// Keep the exclusion list complete every listed file must still exist in collected list
	mut stale := []string{}
	for rel in c_known_diff {
		if rel !in known_seen {
			stale << rel
		}
	}
	assert stale.len == 0, 'stale c_known_diff entries (no longer walked): ${stale}'
}
