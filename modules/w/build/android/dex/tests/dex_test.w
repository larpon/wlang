$import mem
$import encoding.binary
$import os
$import strings
$import w.build.android.dex

struct Tools {
	javac        string
	android_jar  string
	lambda_stubs string
	d8           string
	dexdump      string
	has_tools    bool
}

fn newest_dir(dir string, file string, a mem.Allocator) string {
	entries := os.ls(dir, a) or { return '' }
	entries.sort()
	for i := entries.len - 1; i >= 0; i-- {
		path :: os.join_path(dir, entries[i], file, a)
		if os.exists(path, a) {
			return os.join_path_single(dir, entries[i], a)
		}
	}
	return ''
}

fn find_tools(a mem.Allocator) Tools {
	// TODO: use functionality of `android.sdk` / `jni` when we add it
	t := Tools{}
	java_home :: os.getenv('JAVA_HOME', a) or { '' }
	t.javac = if java_home != '' { os.join_path(java_home, 'bin', 'javac', a) } else { 'javac' }
	if java_home != '' {
		os.setenv('PATH', '${java_home}/bin:${os.getenv_or('PATH', '', a)}'@(a), true)
	}
	if os.execute('${t.javac} -version'@(a), a).exit_code != 0 {
		return t
	}
	sdk := os.getenv_or('ANDROID_HOME', '', a)
	if sdk == '' {
		sdk = os.getenv_or('ANDROID_SDK_ROOT', '', a)
	}
	if sdk == '' {
		return t
	}
	build_tools :: newest_dir(os.join_path_single(sdk, 'build-tools', a), 'dexdump', a)
	platform :: newest_dir(os.join_path_single(sdk, 'platforms', a), 'android.jar', a)
	if build_tools == '' || platform == '' {
		return t
	}
	t.android_jar = os.join_path_single(platform, 'android.jar', a)
	t.lambda_stubs = os.join_path_single(build_tools, 'core-lambda-stubs.jar', a)
	t.d8 = os.join_path_single(build_tools, 'd8', a)
	t.dexdump = os.join_path_single(build_tools, 'dexdump', a)
	t.has_tools = os.exists(t.lambda_stubs, a) && os.exists(t.d8, a)
	return t
}

fn join_args(args []string, a mem.Allocator) string {
	b := strings.new_builder(1024, a)
	for arg in args {
		// class names contain `$`
		b.write_string(" '")
		b.write_string(arg)
		b.write_byte(`'`)
	}
	return b.clone(a)
}

fn compile_java(t &Tools, src string, obj string, a mem.Allocator) ![]string {
	os.mkdir_all(obj, allocator: a)!
	sources := os.walk_ext(src, '.java', allocator: a)
	source_args :: join_args(sources, a)
	r :: os.execute('${t.javac} -encoding UTF-8 -nowarn -Xlint:-options -source 1.8 -target 1.8 -bootclasspath ${t.android_jar} -classpath ${t.lambda_stubs} -d ${obj}${source_args} 2>&1'@(a), a)
	if r.exit_code != 0 {
		return error('javac failed: ${r.output}'@error)
	}
	classes := os.walk_ext(obj, '.class', allocator: a)
	classes.sort()
	return classes
}

fn class_names(dump string, a mem.Allocator) []string {
	names := []string{@allocator: a}
	for line in dump.split_into_lines(a) {
		if line.contains('Class descriptor') && !line.contains('$$ExternalSyntheticLambda') {
			names << line.trim_space(a)
		}
	}
	names.sort()
	return names
}

fn test_bad_input() {
	bad := [][]u8{}
	bad << [u8(1), 2, 3, 4]
	dex.convert_bytes(bad, min_api: 21) or {
		assert err.msg().contains('not a class file')
		bad.free()
		return
	}
	assert false
}

fn small_class() []u8 {
	w := binary.Writer{
		order: .big
	}
	w.write_u32(0xcafebabe)
	w.write_u16(0)
	w.write_u16(52)
	texts := ['A', 'java/lang/Object', 'x', 'I', 'run', '()V', 'SourceFile', 'A.java']
	w.write_u16(u16(texts.len + 3))
	for i, text in texts {
		w.write_u8(1) // CONSTANT_Utf8
		w.write_u16(u16(text.len))
		w.write_string(text)
		if i < 2 {
			w.write_u8(7) // CONSTANT_Class
			w.write_u16(u16(2 * i + 1))
		}
	}
	w.write_u16(0x0421) // public abstract super
	w.write_u16(2) // this class
	w.write_u16(4) // super class
	w.write_u16(0) // interfaces
	w.write_u16(1) // fields
	for v in [u16(0), 5, 6, 0] {
		w.write_u16(v)
	}
	w.write_u16(1) // methods
	for v in [u16(0x0401), 7, 8, 0] {
		w.write_u16(v)
	}
	w.write_u16(1) // attributes
	w.write_u16(9)
	w.write_u32(2)
	w.write_u16(10)
	return w.data
}

fn test_truncated_class() ! {
	data := small_class()
	files := dex.convert_bytes([data], min_api: 21)!
	assert files.len == 1
	for n in 0..data.len {
		dex.convert_bytes([data.slice_clone(0, n, context.@allocator)], min_api: 21) or { continue }
		assert false, 'a class file truncated to ${n} of ${data.len} bytes converts'
	}
}

fn test_corpus() ! {
	arena := mem.make_arena(cap: 1024 * 1024, grow: true)
	defer {
		arena.free()
	}
	a :: arena.allocator()
	t :: find_tools(a)
	assert t.has_tools, 'no JDK (JAVA_HOME) or Android SDK (ANDROID_HOME) found'
	root :: os.join_path_single(os.w_tmp_dir(a), 'w_app_android_dex_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(root, a) or {}
	}
	tests_dir :: @code.dir
	classes :: compile_java(&t, os.join_path_single(tests_dir, 'java', a), os.join_path_single(root, 'obj', a), a)!
	out :: os.join_path_single(root, 'out', a)
	os.mkdir_all(out, allocator: a)!
	files :: dex.convert(classes, min_api: 21, allocator: a)!
	assert files.len == 1
	assert files[0].data.len > 1000
	assert files[0].data[4] == `0` && files[0].data[5] == `3` && files[0].data[6] == `5`
	dex.write_files(files, out, a)!
	dump :: os.execute('${t.dexdump} -d ${out}/classes.dex 2>&1'@(a), a)
	assert dump.exit_code == 0, dump.output
	assert dump.output.contains('Lcorpus/Main$$ExternalSyntheticLambda')
	reference :: os.join_path_single(root, 'd8', a)
	os.mkdir_all(reference, allocator: a)!
	class_args :: join_args(classes, a)
	d8 :: os.execute('${t.d8} --min-api 21 --release --lib ${t.android_jar} --output ${reference}${class_args} 2>&1'@(a), a)
	assert d8.exit_code == 0, d8.output
	reference_dump :: os.execute('${t.dexdump} ${reference}/classes.dex'@(a), a)
	assert class_names(dump.output, a) == class_names(reference_dump.output, a)
	// d8 reads dex file again
	redex :: os.join_path_single(root, 'redex', a)
	os.mkdir_all(redex, allocator: a)!
	again :: os.execute('${t.d8} --min-api 24 --lib ${t.android_jar} --output ${redex} ${out}/classes.dex 2>&1'@(a), a)
	assert again.exit_code == 0, again.output
}

fn test_interface_methods() ! {
	arena := mem.make_arena(cap: 1024 * 1024, grow: true)
	defer {
		arena.free()
	}
	a :: arena.allocator()
	t :: find_tools(a)
	if !t.has_tools {
		return
	}
	root :: os.join_path_single(os.w_tmp_dir(a), 'w_app_android_dex_api24_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(root, a) or {}
	}
	tests_dir :: @code.dir
	classes :: compile_java(&t, os.join_path_single(tests_dir, 'java_api24', a), os.join_path_single(root, 'obj', a), a)!
	dex.convert(classes, min_api: 21, allocator: a) or {
		assert err.msg().contains('api24/Greeter.greet()Ljava/lang/String;')
		assert err.msg().contains('min API of 24')
		files :: dex.convert(classes, min_api: 24, allocator: a)!
		assert files[0].data[4] == `0` && files[0].data[5] == `3` && files[0].data[6] == `7`
		dex.write_files(files, root, a)!
		dump :: os.execute('${t.dexdump} -d ${root}/classes.dex 2>&1'@(a), a)
		assert dump.exit_code == 0, dump.output
		return
	}
	assert false
}
