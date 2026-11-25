$test {
	backends: c
	os: nix
}
$import mem
$import os
$import w.build
$import w.exe

fn test_plugin_files() ! {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_build_plugins_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	module_dir := os.join_path(dir, 'modules', 'demo_module', a)
	plugin_dir := os.join_path(module_dir, 'platforms', 'demo', a)
	os.mkdir_all(plugin_dir, allocator: a)!
	file := os.join_path_single(plugin_dir, 'demo.w', a)
	os.write_file(file, 'pub fn plugin() int {\n\treturn 1\n}\n', a)!
	real_file := os.real_path(file, a)
	assert build.plugin_file(module_dir, 'demo', '', a)! == real_file
	assert build.plugin_file(file, 'demo', '', a)! == real_file

	assert build.plugin_file('demo_module', 'demo', dir, a)! == real_file
	assert build.module_plugin_file(os.join_path_single(module_dir, 'demo_module.w', a), 'demo', a) == real_file
	assert build.plugin_name_of(real_file, 'demo', a) == 'demo_module'
	build.plugin_file(os.join_path_single(dir, 'none', a), 'demo', '', a) or {
		assert err.msg().contains('not found')
	}
	args := build.plugin_args(['demo_module:size=3', 'other:x=1', 'demo_module:name=a=b'], 'demo_module', a)
	assert args.len == 2 && args[0].key == 'size' && args[0].value == '3' && args[1].value == 'a=b'
	root := exe.root(allocator: a)!
	assert !build.is_trusted_plugin('demo_module', real_file, root, []string{}, a)
	assert build.is_trusted_plugin('demo_module', real_file, root, ['demo_module'], a)
	assert build.is_trusted_plugin('demo_module', real_file, dir, []string{}, a)
}

fn test_plugin_trust_covers_all_files() ! {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_build_plugin_trust_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	plugin_dir := os.join_path(dir, 'modules_evil', 'demo', 'platforms', 'demo', a)
	os.mkdir_all(plugin_dir, allocator: a)!
	file := os.join_path_single(plugin_dir, 'demo.w', a)
	os.write_file(file, 'pub fn plugin() int {\n\treturn 1\n}\n', a)!
	os.write_file(os.join_path_single(plugin_dir, 'main.c', a), 'int x;\n', a)!
	before := build.plugin_hash(file, a)
	os.write_file(os.join_path_single(plugin_dir, 'main.c', a), 'int y;\n', a)!
	assert build.plugin_hash(file, a) != before
	assert !build.is_trusted_plugin('demo', os.real_path(file, a), dir, []string{}, a)

	git_dir := os.join_path_single(plugin_dir, '.git', a)
	os.mkdir_all(git_dir, allocator: a)!
	same := build.plugin_hash(file, a)
	os.write_file(os.join_path_single(git_dir, 'index', a), 'changed', a)!
	assert build.plugin_hash(file, a) == same
}

fn test_plugins_of_the_project_are_not_shipped() ! {
	a := mem.default_allocator()
	dir := os.real_path(os.w_tmp_dir(a), a)
	project := os.join_path_single(dir, 'w_build_plugin_project_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(project, a) or {}
	}
	plugin_dir := os.join_path(project, 'modules', 'demo', 'platforms', 'demo', a)
	os.mkdir_all(plugin_dir, allocator: a)!
	file := os.join_path_single(plugin_dir, 'demo.w', a)
	os.write_file(file, 'pub fn plugin() int {\n\treturn 1\n}\n', a)!
	wd := os.getwd(a)
	os.chdir(project)!
	defer {
		os.chdir(wd) or {}
	}
	path := os.real_path(file, a)
	assert !build.is_trusted_plugin('demo', path, '', []string{}, a)
	plugins := [build.CompiledInPlugin{path: 'demo/platforms/demo/demo.w'}]
	if _ := build.compiled_in_plugin(plugins, path, '', a) {
		assert false, 'a plugin of the project is not compiled in'
	}

	is_compiled_in := if _ := build.compiled_in_plugin(plugins, path, project, a) { true } else { false }
	assert is_compiled_in
}
