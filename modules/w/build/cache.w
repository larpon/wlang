// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import math
$import mem
$import os
$import time

// cache_dir returns the cache directory of the app builder, `<os.cache_dir()>/w`.
// NOTE: the returned path may not exist on disk.
pub fn cache_dir(a mem.Allocator) string {
	return os.join_path_single(os.cache_dir(a), 'w', a)
}

// clean_cache removes the compiled plugins and the build caches `dirs` (relative to `cache_dir`).
// Pass `true` for `all` to clear all cache directories, including downloads and debug keystores, etc.
pub fn clean_cache(dirs []string, all bool, a mem.Allocator) ! {
	root := cache_dir(a)
	if all {
		os.rmdir_all(root, a) or {}
		return
	}
	for dir in build_cache_dirs(dirs, a) {
		os.rmdir_all(os.join_path_single(root, dir, a), a) or {}
	}
}

fn build_cache_dirs(dirs []string, a mem.Allocator) []string {
	out := []string{@allocator: a}
	out << 'plugins'
	for dir in dirs {
		out << dir
	}
	return out
}

c_prune_age_seconds :: i64(30 * 24 * 60 * 60)
c_prune_interval_seconds :: i64(24 * 60 * 60)

// prune_cache removes cache entries older than `c_prune_interval_seconds` in `dirs`
// NOTE: `dirs` are relative to `cache_dir`
pub fn prune_cache(dirs []string, a mem.Allocator) {
	root := cache_dir(a)
	marker := os.join_path_single(root, '.pruned', a)
	now := time.now().unix()
	if os.exists(marker, a) && now - os.file_last_mod_unix(marker, a) < c_prune_interval_seconds {
		return
	}
	os.mkdir_all(root, allocator: a) or { return }
	os.write_file(marker, '', a) or { return }
	for dir in build_cache_dirs(dirs, a) {
		prune_dir(os.join_path_single(root, dir, a), now, a)
	}
}

// prune_dir removes contents of `dir` older than `c_prune_age_seconds`
// See also: `cc.mark_used`
fn prune_dir(dir string, now i64, a mem.Allocator) {
	entries := os.ls(dir, a) or { return }
	for entry in entries {
		path := os.join_path_single(dir, entry, a)
		if !os.is_dir(path, a) {
			if now - os.file_last_mod_unix(path, a) > c_prune_age_seconds {
				os.rm(path, a) or {}
			}
			continue
		}
		newest := i64(-1)
		for f in os.ls(path, a) or { []string{@allocator: a} } {
			file := os.join_path_single(path, f, a)
			if !os.is_dir(file, a) {
				newest = math.max(newest, os.file_last_mod_unix(file, a))
			}
		}
		if newest < 0 {
			prune_dir(path, now, a)
			if (os.ls(path, a) or { []string{@allocator: a} }).len == 0 {
				os.rmdir(path, a) or {}
			}
		} else if now - newest > c_prune_age_seconds {
			os.rmdir_all(path, a) or {}
		}
	}
}
