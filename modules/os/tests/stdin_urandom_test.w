$test {
	os: nix
}

$import os
$import w.exe

fn reader_cmd(mode string) string {
	a :: context.@allocator
	wlang :: exe.w(allocator: a) or { panic(err.msg()) }
	backend :: $if @backend.c { 'c' } $else { 'vm' }
	reader :: os.join_path(@code.dir, 'testdata', 'stdin_reader.w', a)
	return '${wlang} -b ${backend} run ${reader} ${mode}'
}

fn test_read_stdin() {
	a :: context.@allocator
	tmp :: os.w_tmp_dir(a)
	backend :: $if @backend.c { 'c' } $else { 'vm' }
	in_path :: os.join_path(tmp, 'w_os_stdin_urandom_test_${backend}_${os.getpid()}_in.bin', a)
	out_path :: os.join_path(tmp, 'w_os_stdin_urandom_test_${backend}_${os.getpid()}_out.bin', a)

	gen :: os.execute("{ head -c 3145728 /dev/urandom; printf '\\000\\032\\r\\n'; } > ${in_path}", a)
	assert gen.exit_code == 0
	r :: os.execute('${reader_cmd('read_stdin')} ${out_path} < ${in_path}', a)
	assert r.exit_code == 0
	assert r.output == '3145732\n'
	same :: os.execute('cmp ${in_path} ${out_path}', a)
	os.rm(in_path, a) or {}
	os.rm(out_path, a) or {}
	assert same.exit_code == 0
}
