import os
import w.build

const c_repo_root = os.real_path(@VMODROOT)

// List of files relative to the project root that `w fmt` does not (yet) formats identical to how the file is at this
// point in time. A file may be in this list simply because it is not yet formatted - but it may also be here because
// the formatter breaks or mis-formats the file. It is WIP and a goal to bring this list to zero so the complete repo
// can be formatted in one go.
const c_known_diff = [
	'tests/cmd/w/errors/array_init_bad_key.w',
	'tests/cmd/w/errors/call_group_expr.w',
	'tests/cmd/w/errors/comptime_else_if_missing_dollar.w',
	'tests/cmd/w/errors/comptime_else_missing_dollar.w',
	'tests/cmd/w/errors/for_in_range_with_key.w',
	'tests/cmd/w/errors/foreign_symbol_same_as_ident.w',
	'tests/cmd/w/errors/if_expr_non_expr_branch.w',
	'tests/cmd/w/errors/method_receiver_amp_array.w',
	'tests/cmd/w/errors/number_hex_odd_group.w',
	'tests/cmd/w/errors/number_underscore_after_b.w',
	'tests/cmd/w/errors/number_underscore_after_e.w',
	'tests/cmd/w/errors/number_underscore_after_o.w',
	'tests/cmd/w/errors/number_underscore_after_sign.w',
	'tests/cmd/w/errors/number_underscore_after_x.w',
	'tests/cmd/w/errors/number_underscore_at_end.w',
	'tests/cmd/w/errors/number_underscore_at_end_decimal.w',
	'tests/cmd/w/errors/shadow_array.w',
	'tests/cmd/w/errors/shadow_bool.w',
	'tests/cmd/w/errors/shadow_char.w',
	'tests/cmd/w/errors/shadow_f32.w',
	'tests/cmd/w/errors/shadow_f64.w',
	'tests/cmd/w/errors/shadow_i16.w',
	'tests/cmd/w/errors/shadow_i32.w',
	'tests/cmd/w/errors/shadow_i64.w',
	'tests/cmd/w/errors/shadow_i8.w',
	'tests/cmd/w/errors/shadow_int.w',
	'tests/cmd/w/errors/shadow_isize.w',
	'tests/cmd/w/errors/shadow_rune.w',
	'tests/cmd/w/errors/shadow_string.w',
	'tests/cmd/w/errors/shadow_u16.w',
	'tests/cmd/w/errors/shadow_u32.w',
	'tests/cmd/w/errors/shadow_u64.w',
	'tests/cmd/w/errors/shadow_u8.w',
	'tests/cmd/w/errors/shadow_usize.w',
	'tests/cmd/w/errors/shadow_void.w',
	'tests/cmd/w/map_pure.w',
	'tests/errors/cat/checker/error_compile_time_if_else_form_mismatch.w',
	'tests/errors/cat/checker/error_enum_lowercase.w',
	'tests/errors/cat/checker/error_fixed_array_init_cap_key.w',
	'tests/errors/cat/checker/error_fixed_array_init_len_key.w',
	'tests/errors/cat/checker/error_struct_lowercase.w',
	'tests/errors/cat/checker/error_union_lowercase.w',
	'tests/errors/cat/error_256_fn_params.w',
	'tests/errors/cat/error_if_expr_non_expr_branch.w',
	'tests/errors/cat/error_option_result_error_propagation_requires_option_or_result.w',
	'tests/errors/cat/error_option_result_option_propagation_requires_option.w',
	'tests/errors/cat/error_option_result_or_block_bare_error.w',
	'tests/errors/cat/error_option_result_or_block_wrong_primitive_last_stmt.w',
	'tests/errors/cat/error_option_result_or_block_wrong_type_last_stmt.w',
	'tests/errors/cat/error_option_result_propagation_from_plain_fn.w',
	'tests/errors/cat/error_option_result_return_error_from_option.w',
	'tests/errors/cat/error_option_result_return_error_requires_result.w',
	'tests/errors/cat/error_option_result_return_none_in_result.w',
	'tests/errors/cat/error_option_result_return_none_requires_option.w',
	'tests/errors/cat/error_option_result_return_unhandled_result.w',
	'tests/errors/cat/error_struct_instance_expr.w',
	'tests/errors/cat/error_union_instance_expr.w',
	'tests/errors/lexer/error_double_star_power.w',
	'tests/errors/lexer/error_double_star_spaced.w',
	'tests/errors/lexer/error_number_hex_odd_group.w',
	'tests/errors/lexer/error_number_underscore_after_b.w',
	'tests/errors/lexer/error_number_underscore_after_e.w',
	'tests/errors/lexer/error_number_underscore_after_o.w',
	'tests/errors/lexer/error_number_underscore_after_sign.w',
	'tests/errors/lexer/error_number_underscore_after_x.w',
	'tests/errors/lexer/error_number_underscore_at_end.w',
	'tests/errors/lexer/error_number_underscore_at_end_decimal.w',
	'tests/errors/lexer/error_unknown_token.w',
	'tests/errors/parser/error_array_5x_amp_value_type.w',
	'tests/errors/parser/error_array_double_amp_value_type.w',
	'tests/errors/parser/error_array_quad_amp_value_type.w',
	'tests/errors/parser/error_array_triple_amp_value_type.w',
	'tests/errors/parser/error_attribute_dangling.w',
	'tests/errors/parser/error_attribute_no_ident.w',
	'tests/errors/parser/error_attribute_on_union.w',
	'tests/errors/parser/error_attribute_too_many.w',
	'tests/errors/parser/error_block_scopes_assign_to_self.w',
	'tests/errors/parser/error_fixed_array_double_amp_value_type.w',
	'tests/errors/parser/error_import_missing_alias.w',
	'tests/errors/parser/error_method_receiver_amp_array.w',
	'tests/errors/parser/error_method_receiver_array_double_amp.w',
	'tests/errors/parser/error_method_receiver_array_triple_amp.w',
	'tests/errors/parser/error_method_receiver_fixed_array_double_amp.w',
	'tests/errors/parser/error_parse_error_compile_time_ident.w',
	'tests/errors/parser/error_positional_after_named.w',
	'tests/errors/parser/error_wrong_primitive_type.w',
	'tests/lexer/error_lexer_test.w',
	'tests/lexer/lexer_basic_test.w',
	'tests/parser/error_block_stmt.w',
	'tests/parser/error_decl_contain_self.w',
	'tests/parser/error_decl_self.w',
	'tests/parser/error_foreign_symbol_same_as_ident.w',
	'tests/parser/error_trailing_struct_syntax_overflow.w',
	'tests/parser/long_if_else_group_logic_stmt.w',
]!

fn test_repo_w_files_format_clean() {
	w_bin := build.w(name: 'w_for_fmt_repo_tests') or { panic(err) }

	tmp := os.join_path(os.temp_dir(), 'w_fmt_repo_scan.w')
	defer {
		os.rm(tmp) or {}
	}

	w_files := os.walk_ext(c_repo_root, '.w')
	assert w_files.len > 0, 'no `.w` files found under ${c_repo_root}'

	mut unexpected := []string{} // differs from output but not listed in `c_known_diff`
	mut stale := []string{} // listed in `c_known_diff` but already formats
	for f in w_files {
		rel := f[c_repo_root.len + 1..]
		content := os.read_file(f) or { panic('${f}: ${err.msg()}') }
		os.write_file(tmp, content) or { panic('${tmp}: ${err.msg()}') }
		res := os.execute('"${w_bin}" fmt "${tmp}"')
		differs := res.exit_code != 0 || res.output != content
		is_known := rel in c_known_diff
		if differs && !is_known {
			unexpected << rel
		} else if !differs && is_known {
			stale << rel
		}
	}

	if unexpected.len > 0 {
		eprintln('[fmt] ${unexpected.len} file(s) changed by `w fmt` but missing from `c_known_diff`:')
		for r in unexpected {
			eprintln('  ${r}')
		}
	}
	if stale.len > 0 {
		eprintln('[fmt] ${stale.len} `c_known_diff` entry(ies) now format clean, they should be removed:')
		for r in stale {
			eprintln('  ${r}')
		}
	}
	assert unexpected.len == 0, '${unexpected.len} `.w` file(s) not formatted and not in `c_known_diff`'
	assert stale.len == 0, '${stale.len} stale `c_known_diff` entry(ies)'
}
