// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import semver

// is_version returns `true` if `s` is `x.y` or `x.y.z` with only digits.
pub fn is_version(s string) bool {
	dots := s.count('.')
	if dots < 1 || dots > 2 {
		return false
	}
	for c in s {
		if !(c.is_digit() || c == `.`) {
			return false
		}
	}
	return !s.starts_with('.') && !s.ends_with('.') && !s.contains('..')
}

// sort_versions sorts `names` highest version first. Names that are not versions (see `semver.coerce`) are placed last, in name order.
pub fn sort_versions(names &[]string) {
	names.sort()
	// insertion sort, lists are expected to be short
	for i := 1; i < names.len; i++ {
		for j := i; j > 0 && is_lower_version(names[j - 1], names[j]); j-- {
			tmp := names[j - 1]
			names[j - 1] = names[j]
			names[j] = tmp
		}
	}
}

fn is_lower_version(a string, b string) bool {
	al := context.temp_allocator
	vb := semver.coerce(b, al) or { return false }
	va := semver.coerce(a, al) or { return true }
	return va < vb
}

// semver_of returns the semantic version in `s` (see `semver.coerce`), `0.0.0` if it has none.
pub fn semver_of(s string, a mem.Allocator) semver.Version {
	return semver.coerce(s, a) or { semver.version(0, 0, 0) }
}

// ls_dirs_version_sorted returns the names of the directories in `path` highest version first.
pub fn ls_dirs_version_sorted(path string, a mem.Allocator) []string {
	dirs := []string{@allocator: a}
	entries := os.ls(path, a) or { return dirs }
	for entry in entries {
		if os.is_dir(os.real_path(os.join_path_single(path, entry, a), a), a) {
			dirs << entry
		}
	}
	sort_versions(&dirs)
	return dirs
}
