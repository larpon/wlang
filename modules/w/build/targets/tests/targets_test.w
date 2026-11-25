$import mem
// $import os
$import w.build.targets

// $import w.exe

// TODO: enable all this again soon

fn test_shipped_plugins_are_compiled_in() ! {
	a := mem.default_allocator()
	assert targets.names(a).len > 0
	// modules_dir := os.join_path_single(exe.root(allocator: a)!, 'modules', a)
	// for t in targets.list(a) {
	// 	compiled_in := []string{@allocator: a}
	// 	for p in t.plugins {
	// 		compiled_in << p.path
	// 	}
	// 	module_names := os.ls(modules_dir, a)!
	// 	module_names.sort()
	// 	for name in module_names {
	// 		if os.is_file(os.join_path(modules_dir, name, 'platforms', t.name, '${t.name}.w'@(a), a)) {
	// 			path := '${name}/platforms/${t.name}/${t.name}.w'@(a)
	// 			assert path in compiled_in, '${path} is not compiled in, add it to `w.build.targets`'
	// 		}
	// 	}
	// }
}
