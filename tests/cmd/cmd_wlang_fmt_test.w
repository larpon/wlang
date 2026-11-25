// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c // no need to run this twice, also no OS threads on VM currently
}

$import os
$import w.test.build
$import w.util.jobs

// List of files relative to the project root that `wlang fmt` does not (yet) formats identical to how the file
// is at this point in time. A file may be in this list simply because it is not yet formatted - but it may also be
// here because the formatter breaks or mis-formats the file. It is WIP and a goal to bring this list to zero so the
// complete repo can be formatted in one go.
// NOTE: commented out while empty, a fixed array size must be greater than zero
// c_w_fmt_ignore_file :: [1]string{
// 	'path/to/file.w',
// }

// fn is_ignored_file(rel string) bool {
// 	for ignore_file in c_w_fmt_ignore_file {
// 		if rel == ignore_file {
// 			return true
// 		}
// 	}
// 	return false
// }

fn test_dot_w_file_is_formatted() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_fmt_repo_tests', allocator: a) or { panic(err.msg()) }
	dir := os.join_path(os.w_tmp_dir(a), 'w_fmt_dot_w_file_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	dot_w_file := os.join_path(dir, '.w', a)
	os.write_file(dot_w_file, "flags :: [ '-a' ]\napp :: App{\nname: 'x'\n}\n", a) or { panic(err.msg()) }
	res := os.execute('"${w_bin}" fmt -verify "${dir}"'@(a), a)
	assert res.exit_code != 0, res.output
	res_file := os.execute('"${w_bin}" fmt -w "${dot_w_file}"'@(a), a)
	assert res_file.exit_code == 0, res_file.output
	assert os.read_file(dot_w_file, a) or { '' } == "flags :: ['-a']\napp :: App{\n\tname: 'x'\n}\n"
}

fn test_repo_w_files_format_clean() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_fmt_repo_tests', allocator: a) or { panic(err.msg()) }
	repo_root := os.real_path(os.join_path(@code.dir, '..', '..', a), a)

	// NOTE: use PID to keep parallel runs separate
	dir := os.join_path(os.w_tmp_dir(a), 'w_fmt_repo_scan_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}

	w_files := os.walk_ext(repo_root, '.w', allocator: a)
	assert w_files.len > 0, 'no `.w` files found under ${repo_root}'

	rels := []string{@allocator: a}
	contents := []string{@allocator: a}
	cmds := []string{@allocator: a}
	for f in w_files {
		rel := f.substr(int(repo_root.len) + 1, int(f.len), a)
		content := os.read_file(f, a) or { panic('${f}: ${err.msg()}') }
		// NOTE: a plain `.w` name, so every file is formatted the same way regardless of its name
		tmp := os.join_path(dir, '${cmds.len}.w'@(a), a)
		os.write_file(tmp, content, a) or { panic('${tmp}: ${err.msg()}') }
		rels << rel
		contents << content
		cmds << '"${w_bin}" fmt "${tmp}"'@(a)
	}
	results := jobs.execute(cmds, allocator: a)

	unexpected := []string{@allocator: a} // differs from output but not listed in `c_w_fmt_ignore_file`
	// stale := []string{@allocator: a} // listed in `c_w_fmt_ignore_file` but already formats
	for i, rel in rels {
		res := results[i]
		differs := res.exit_code != 0 || res.output != contents[i]
		// is_known := is_ignored_file(rel)
		// if differs && !is_known {
		// 	unexpected << rel
		// } else if !differs && is_known {
		// 	stale << rel
		// }
		if differs {
			unexpected << rel
		}
	}

	if unexpected.len > 0 {
		eprintln('${unexpected.len} file(s) changed by `wlang fmt` but missing from `c_w_fmt_ignore_file`:'@(a))
		for r in unexpected {
			eprintln('  ${r}'@(a))
		}
	}
	// if stale.len > 0 {
	// 	eprintln('${stale.len} `c_w_fmt_ignore_file` entry(ies) now format clean, they should be removed:'@(a))
	// 	for r in stale {
	// 		eprintln('  ${r}'@(a))
	// 	}
	// }
	assert unexpected.len == 0, '${unexpected.len} `.w` file(s) not formatted and not in `c_w_fmt_ignore_file`'
	// assert stale.len == 0, '${stale.len} stale `c_w_fmt_ignore_file` entry(ies)'
}
