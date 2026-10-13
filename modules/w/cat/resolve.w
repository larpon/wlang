// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os

pub fn resolve_import_path(path string, source_file string, module_dirs []string, a mem.Allocator) ?string {
	if path.starts_with('./') || path.starts_with('../') {
		return resolve_import_path_from_string(path, source_file, a)
	}
	return resolve_import_path_from_segments(path, module_dirs, a)
}

fn resolve_import_path_from_segments(path string, module_dirs []string, a mem.Allocator) ?string {
	if int(path.len) == 0 {
		return none
	}
	name := path.all_after_last('.', a)
	defer {
		a.free(name.str)
	}
	for _, root in module_dirs {
		module_path := join_module_path(root, path, a)
		fname := '${name}.w'@(a)
		mf := os.join_path(module_path, fname, a)
		a.free(fname.str)
		found := os.is_dir(module_path, a) && os.is_file(mf, a)
		a.free(module_path.str)
		if !found {
			a.free(mf.str)
			continue
		}
		// NOTE: the host joins module paths onto `@VMODROOT`, always absolute; the port's
		// first module dir is relative to the working directory, so resolve it here - the
		// input registry records this path (`is_input_from_builtin` matches on it)
		abs := os.real_path(mf, a)
		a.free(mf.str)
		return abs
	}
	return none
}

// resolve_import_path_from_string resolves a path $import (string source, no AST needed).
fn resolve_import_path_from_string(rel_path string, source_file string, a mem.Allocator) ?string {
	if source_file == '' {
		return none
	}
	source_dir := os.dir(source_file, a)
	base := os.base(rel_path, a)
	joined := os.join_path(source_dir, rel_path, a)
	resolved_dir := os.real_path(joined, a)
	fname := '${base}.w'@(a)
	mf := os.join_path(resolved_dir, fname, a)
	found := os.is_dir(resolved_dir, a) && os.is_file(mf, a)
	a.free(source_dir.str)
	a.free(base.str)
	a.free(joined.str)
	a.free(resolved_dir.str)
	a.free(fname.str)
	if !found {
		a.free(mf.str)
		return none
	}
	return mf
}

// resolve_load_path resolves the file path for a $load statement.
pub fn resolve_load_path(load_path string, source_file string, a mem.Allocator) ?string {
	code_file_path := load_path.clone(a)
	if load_path.starts_with('./') || load_path.starts_with('../') {
		if source_file == '' {
			a.free(code_file_path.str)
			return none
		}
		source_dir := os.dir(source_file, a)
		joined := os.join_path(source_dir, load_path, a)
		a.free(code_file_path.str)
		code_file_path = os.real_path(joined, a)
		a.free(source_dir.str)
		a.free(joined.str)
	}
	if !os.is_file(code_file_path, a) {
		a.free(code_file_path.str)
		return none
	}
	return code_file_path
}

// join_module_path returns `<root>/<path>` with the `.` module separators as `/`.
fn join_module_path(root string, path string, a mem.Allocator) string {
	buf := []u8{cap: int(root.len) + int(path.len) + 2, @allocator: a}
	for i := 0; i < int(root.len); i++ {
		buf << root.at(i)
	}
	buf << `/`
	for i := 0; i < int(path.len); i++ {
		ch := path.at(i)
		if ch == `.` {
			buf << `/`
		} else {
			buf << ch
		}
	}
	buf << `\0` // the `os` fns hand the bytes to C
	return string{str: &u8(buf.data), len: u32(int(buf.len) - 1)}
}
