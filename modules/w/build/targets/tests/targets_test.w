$import mem
$import os
$import w.exe
$import w.wlang
$import w.build.targets

fn test_shipped_plugins_are_compiled_in() ! {
	a := mem.default_allocator()
	assert targets.names(a).len > 0
	modules_dir := os.join_path_single(exe.root(allocator: a)!, 'modules', a)
	for t in targets.list(a) {
		compiled_in := []string{@allocator: a}
		for p in t.plugins {
			compiled_in << p.path
		}
		module_names := os.ls(modules_dir, a)!
		module_names.sort()
		for name in module_names {
			if os.is_file(os.join_path(modules_dir, name, 'platforms', t.name, '${t.name}.w'@(a), a)) {
				path := '${name}/platforms/${t.name}/${t.name}.w'@(a)
				assert path in compiled_in, '${path} is not compiled in, add it to `w.build.targets`'
			}
		}
	}
}

fn test_wlang_knows_the_targets() {
	a := mem.default_allocator()
	all := targets.list(a)
	app_targets := wlang.c_targets
	assert app_targets.len == all.len, 'add the targets of `w.build.targets` to `wlang.c_targets`'
	for i, t in all {
		at := app_targets[i]
		assert at.name == t.name && at.package_exts == t.package_exts && at.apps_only == t.apps_only, '`wlang.c_targets` has a different `${t.name}`'
	}
}
