// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import os
import w.ast

// resolve_import_path resolves the file path for an $import statement.
pub fn resolve_import_path(code_ast ast.AST, import_stmt ast.ImportStmt, source_file string) ?string {
	source_expr := code_ast.expr(import_stmt.source)
	return match source_expr {
		ast.IdentExpr {
			// Stdlib: @VMODROOT/modules/<name>/<name>.w
			module_ident := source_expr.value
			module_path := os.join_path(@VMODROOT, 'modules', module_ident)
			mf := os.join_path(module_path, '${module_ident}.w')
			if !os.is_dir(module_path) || !os.is_file(mf) {
				return none
			}
			mf
		}
		ast.StringExpr {
			if source_file == '' {
				return none
			}
			rel_path := source_expr.value
			source_dir := source_file.all_before_last(os.path_separator)
			base := os.base(rel_path)
			resolved_dir := os.real_path(os.join_path(source_dir, rel_path))
			mf := os.join_path(resolved_dir, '${base}.w')
			if !os.is_dir(resolved_dir) || !os.is_file(mf) {
				return none
			}
			mf
		}
		else {
			none
		}
	}
}

// resolve_load_path resolves the file path for a $load statement.
pub fn resolve_load_path(load_path string, source_file string) ?string {
	mut code_file_path := load_path
	if code_file_path.starts_with('.${os.path_separator}')
		|| code_file_path.starts_with('..${os.path_separator}') {
		if source_file == '' {
			return none
		}
		source_dir := source_file.all_before_last(os.path_separator)
		code_file_path = os.real_path(os.join_path(source_dir, code_file_path))
	}
	if !os.is_file(code_file_path) {
		return none
	}
	return code_file_path
}
