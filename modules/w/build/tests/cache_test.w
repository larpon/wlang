$test {
	backends: c
	os: nix
}
$import mem
$import os
$import w.build

fn test_prune_cache() ! {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_build_prune_${os.getpid()}'@(a), a)
	had_cache_home :: os.issetenv('XDG_CACHE_HOME')
	old_cache_home :: os.getenv('XDG_CACHE_HOME', a) or { '' }
	defer {
		if had_cache_home {
			os.setenv('XDG_CACHE_HOME', old_cache_home, true)
		} else {
			os.unsetenv('XDG_CACHE_HOME')
		}
		os.rmdir_all(dir, a) or {}
	}
	os.setenv('XDG_CACHE_HOME', dir, true)
	root := build.cache_dir(a)
	paths := [
		't/out/amd64/old/app',
		't/out/amd64/new/app',
		't/out/arm64/old/app',
		't/obj/old/x.o',
		't/obj/used/x.o',
		't/obj/used/.used',
		't/obj/new/x.o',
	]
	for p in paths {
		path := os.join_path_single(root, p, a)
		os.mkdir_all(os.dir(path, a), allocator: a)!
		os.write_file(path, '', a)!
		if !p.contains('new') && !p.ends_with('.used') {
			assert os.execute('touch -d "40 days ago" "${path}"'@(a), a).exit_code == 0
		}
	}
	build.prune_cache(['t/out', 't/obj'], a)
	exists := []string{@allocator: a}
	for p in ['t/out/amd64/old', 't/out/amd64/new', 't/out/arm64', 't/obj/old', 't/obj/used', 't/obj/new'] {
		if os.exists(os.join_path_single(root, p, a), a) {
			exists << p
		}
	}
	assert exists == ['t/out/amd64/new', 't/obj/used', 't/obj/new']
}
