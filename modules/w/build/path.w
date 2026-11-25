// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os

pub dot_exe :: $if @os.windows { '.exe' } $else { '' } // `.exe` on Windows

pub dot_bat :: $if @os.windows { '.bat' } $else { '' } // `.bat` on Windows

// TODO: move to `os`
// expand_home returns `path` with a leading `~` replaced by the home directory.
pub fn expand_home(path string, a mem.Allocator) string {
	if path == '~' {
		return os.home_dir(a)
	}
	if path.starts_with('~/') || path.starts_with('~\\') {
		return os.join_path_single(os.home_dir(a), path.substr(2, int(path.len), a), a)
	}
	return path
}

// env_path returns the value of the environment variable `name` with `~` expanded, or an empty string.
pub fn env_path(name string, a mem.Allocator) string {
	v := os.getenv(name, a) or { return '' }
	return expand_home(v.trim_space(a), a)
}

// is_runnable returns `true` if `path` can be run
pub fn is_runnable(path string, a mem.Allocator) bool {
	$if @os.windows {
		return os.is_file(path, a)
	} $else {
		return os.is_file(path, a) && os.is_executable(path, a)
	}
}
