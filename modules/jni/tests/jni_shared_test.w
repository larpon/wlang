$test {
	backends: c
}

$import os
$import jni

fn test_java_loads_w_library() {
	libjvm := jni.find_libjvm() or { panic('no JVM found, install a JDK or set JAVA_HOME: ${err.msg()}') }
	java_home := os.dir(os.dir(os.dir(libjvm)))
	javac := os.join_path(java_home, 'bin', 'javac')
	java := os.join_path(java_home, 'bin', 'java')
	wlang := os.getenv('W_EXE') or { panic('`W_EXE` is not set') }
	out_dir := os.join_path(os.w_tmp_dir(), 'jni_shared_test_${os.getpid()}')
	os.mkdir_all(out_dir) or { panic(err.msg()) }
	defer {
		os.rmdir_all(out_dir) or {}
	}
	lib := os.join_path(out_dir, 'libjni_shared_test.so')
	lib_source := os.join_path(@code.dir, 'shared', 'jni_shared_lib.w')
	built := os.execute('${wlang} -shared -o ${lib} ${lib_source}')
	assert built.exit_code == 0, built.output
	source := os.join_path(@code.dir, 'shared', 'io', 'w', 'SharedTest.java')
	compiled := os.execute('${javac} -d ${out_dir} ${source}')
	assert compiled.exit_code == 0, compiled.output
	res := os.execute('${java} -Xcheck:jni -cp ${out_dir} -Djava.library.path=${out_dir} io.w.SharedTest')
	assert res.exit_code == 0, res.output
	assert res.output.contains('5 hello Java from W'), res.output
}
