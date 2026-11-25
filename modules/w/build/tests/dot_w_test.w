$test {
	backends: c
	os: nix
}
$import mem
$import os
$import w.build
$import w.dotw

fn test_app_flags() {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_build_dot_w_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	path := os.join_path_single(dir, '.w', a)
	os.write_file(path, "w :: DotW{
	app: App{
		name:   'Demo'
		id:     'org.w.demo'
		icon:   'art/icon.png'
		assets: ['assets', '/abs']
	}
}
", a) or { panic(err.msg()) }
	dot_w_file := dotw.load(path, a) or { panic(err.msg()) }
	defer {
		dot_w_file.free()
	}
	real_dir := os.real_path(dir, a)
	assert build.app_flags(&dot_w_file, a) == [
		'-app-name',
		'Demo',
		'-app-id',
		'org.w.demo',
		'-icon',
		os.join_path(real_dir, 'art', 'icon.png', a),
		'-assets',
		os.join_path_single(real_dir, 'assets', a),
		'-assets',
		'/abs',
	]
}
