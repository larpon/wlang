// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import os
import w.ast

// resolve_import_path resolves the file path for an $import statement.
pub fn resolve_import_path(import_stmt ast.ImportStmt, source_file string) ?string {
	if import_stmt.is_file_path {
		return resolve_import_path_from_string(import_stmt.path, source_file)
	}
	return resolve_import_path_from_segments(import_stmt.path.split('.'))
}

// resolve_import_path_from_segments resolves a (potenitally nested) `$import x.y` resolves to `modules/x/y/y.w`.
fn resolve_import_path_from_segments(segments []string) ?string {
	if segments.len == 0 {
		return none
	}
	rel := segments.join(os.path_separator)
	fname := '${segments.last()}.w'
	for root in module_roots() {
		module_path := os.join_path(root, rel)
		mf := os.join_path(module_path, fname)
		if os.is_dir(module_path) && os.is_file(mf) {
			return os.real_path(mf)
		}
	}
	return none
}

fn module_roots() []string {
	return [os.join_path(os.getwd(), 'modules'),
		os.join_path(os.dir(os.dir(os.executable())), 'modules'),
		os.join_path(@VMODROOT, 'modules')]
}

// resolve_import_path_from_string resolves a path $import (string source, no AST needed).
fn resolve_import_path_from_string(rel_path string, source_file string) ?string {
	if source_file == '' {
		return none
	}
	source_dir := os.dir(source_file)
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
		source_dir := os.dir(source_file)
		code_file_path = os.real_path(os.join_path(source_dir, code_file_path))
	}
	if !os.is_file(code_file_path) {
		return none
	}
	return code_file_path
}
