$test {
	backends: c // TODO: probably not needed: `w.build` is a compile error on the VM
}

$import mem
$import os
$import w.build

c_orphaned_signal :: 'cat sanity_check_orphaned_nodes orphaned nodes:'

fn test_w_requires_name() {
	build.w() or {
		assert err.msg().contains('requires `name`')
		return
	}
	assert false, 'expected an error for a missing `name`'
}

fn test_w_requires_existing_output_dir() {
	build.w(name: 'w_build_test', output_dir: '/nonexistent/w_build_test_dir') or {
		assert err.msg().contains('existing directory')
		return
	}
	assert false, 'expected an error for a missing `output_dir`'
}

fn test_w_builds_and_caches() {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	w_bin := build.w(name: 'w_build_test', allocator: a) or { panic(err.msg()) }
	assert os.is_executable(w_bin, a)
	res := os.execute('${os.quoted_path(w_bin, a)} -e "println(40 + 2)"'@(a), a)
	assert res.exit_code == 0, res.output
	assert res.output.trim_space(a) == '42'
	// a second build is a cache hit, the same executable
	mod := os.file_last_mod_unix(w_bin, a)
	assert build.w(name: 'w_build_test', allocator: a) or { panic(err.msg()) } == w_bin
	assert os.file_last_mod_unix(w_bin, a) == mod
}

fn test_w_wflags() {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	plain := build.w(name: 'w_build_test', allocator: a) or { panic(err.msg()) }
	w_bin := build.w(name: 'w_build_dump_orphaned_test', wflags: ['-d', 'dump_orphaned'], allocator: a) or {
		panic(err.msg())
	}
	assert w_bin != plain
	res := os.execute('${os.quoted_path(w_bin, a)} -e "fn main() { x := 1 + 2; println(x) }"'@(a), a)
	assert res.exit_code == 0, res.output
	assert res.output.contains(c_orphaned_signal), res.output
}

fn test_w_no_cache() {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	dir := os.join_path(os.temp_dir(a), 'w_build_test_no_cache_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	w_bin := build.w(name: 'w_named', output_dir: dir, cache: false, allocator: a) or { panic(err.msg()) }
	assert w_bin == os.join_path(dir, 'w_named', a)
	assert os.is_executable(w_bin, a)
}
