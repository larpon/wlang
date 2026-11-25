$test {
	backends: c
	os: nix
}
$import mem
$import w.build

fn test_common_options_set() {
	a := mem.default_allocator()
	o := build.make_options(a)
	assert o.set('assets', 'res')!
	assert o.set('assets', 'res')!
	assert o.assets == ['res']
	assert o.set('cflags-arm32', '-mfpu=neon -DARM32')!
	o.flags.cflags << '-O1'
	arm32 := o.flags_of('arm32')
	// user flags should keep order
	assert arm32.cflags == ['-mfpu=neon', '-DARM32', '-O1'] && arm32.defines == []string{}
	assert o.flags_of('arm64').cflags == ['-O1']
	assert o.set('app-id', 'org.w.demo')! && o.app_id == 'org.w.demo'
	assert !o.set('api', '34')!
}
