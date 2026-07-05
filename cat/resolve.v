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
			resolve_import_path_from_ident(source_expr.value)?
		}
		ast.MemberExpr {
			resolve_import_path_from_segments(code_ast.ident_path(import_stmt.source)?)
		}
		ast.BasicLitExpr {
			if source_expr.kind == .string {
				resolve_import_path_from_string(source_expr.value, source_file)
			} else {
				none
			}
		}
		else {
			none
		}
	}
}

// resolve_import_path_from_ident resolves `$import x`
fn resolve_import_path_from_ident(module_ident string) ?string {
	return resolve_import_path_from_segments([module_ident])
}

// resolve_import_path_from_segments resolves a (potenitally nested) `$import x.y` resolves to `modules/x/y/y.w`.
fn resolve_import_path_from_segments(segments []string) ?string {
	if segments.len == 0 {
		return none
	}
	module_path := os.join_path(@VMODROOT, 'modules', segments.join(os.path_separator))
	mf := os.join_path(module_path, '${segments.last()}.w')
	if !os.is_dir(module_path) || !os.is_file(mf) {
		return none
	}
	return mf
}

// resolve_import_path_from_string resolves a path $import (string source, no AST needed).
fn resolve_import_path_from_string(rel_path string, source_file string) ?string {
	if source_file == '' {
		return none
	}
	source_dir := source_file.all_before_last(os.path_separator)
	base := os.base(rel_path)
	resolved_dir := os.real_path(os.join_path(source_dir, rel_path))
	mf := os.join_path(resolved_dir, '${base}.w')
	if !os.is_dir(resolved_dir) || !os.is_file(mf) {
		return none
	}
	return mf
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
