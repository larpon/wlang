$import mem
$import os
$import w.build.android
$import w.build.android.env
$import w.dotw

fn test_options_set_and_output() {
	a := mem.default_allocator()
	o := android.make_options(a)
	o.set('log-tag', 'SDL')!
	o.set('log-tag', 'SDL')!
	assert o.log_tags == ['SDL']
	o.set('package', 'zip') or {
		assert err.msg().contains('`apk` or `aab`')
	}
	o.set('package-id', 'org.w.demo')!
	assert o.common.app_id == 'org.w.demo'
	o.set('version-name', '1.2')!
	assert o.common.version == '1.2'
	o.set('no-such-flag', '') or {
		assert err.msg() == 'unknown Android app flag `-no-such-flag`'
	}
	o.common.app_name = 'My App'
	o.resolve_output()
	assert o.common.output == 'my_app.apk'
	o.common.output = '/tmp/x.aab'
	o.resolve_output()
	assert o.package_format == 'aab' && o.common.output == '/tmp/x.aab'
	o.common.app_id = ''
	o.ensure_launch_fields()
	assert o.common.app_id == 'io.w.android' && o.activity_name == 'WActivity'
}

fn test_dot_w_flags() ! {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_android_dot_w_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	os.mkdir_all(dir, allocator: a)!
	path := os.join_path_single(dir, '.w', a)
	os.write_file(path, "w :: DotW{
	android: Android{
		package_id:    'org.w.demo'
		version_code:  3
		archs:         ['arm64-v8a', 'x86_64']
		icon_mipmaps:  true
		keystore:      Keystore{path: '/k/debug.keystore', alias: 'debug'}
		prod_keystore: Keystore{path: '/k/release.keystore', alias: 'upload'}
	}
}
", a)!
	dot_w_file := dotw.load(path, a)!
	defer {
		dot_w_file.free()
	}
	flags := android.dot_w_flags(&dot_w_file, true, a)
	assert flags == [
		'-package-id',
		'org.w.demo',
		'-version-code',
		'3',
		'-arch',
		'arm64-v8a,x86_64',
		'-icon-mipmaps',
		'-keystore',
		'/k/debug.keystore',
		'-keystore-alias',
		'debug',
		'-keystore',
		'/k/release.keystore',
		'-keystore-alias',
		'upload',
	]
}

fn test_missing_keystore_is_an_error() {
	a := mem.default_allocator()
	o := android.make_options(a)
	o.keystore = os.join_path_single(os.w_tmp_dir(a), 'w_no_such_${os.getpid()}.keystore'@(a), a)
	host := env.Env{}
	android.resolve_keystore(&host, &o) or {
		assert err.msg().contains('is not a file'), err.msg()
		return
	}
	assert false
}
