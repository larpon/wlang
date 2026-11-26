$import os
$import jni

// Tests start a Java VM in the test process. They fail if no JDK is found or the VM can not be created.

@[jni_class: 'io/w/JniTest']
struct JniTest {
	ref &void
}

jvm := jni.JVM{}
classes_dir := ''

jni_test_class := jni.class('io/w/JniTest')
not_fn := jni.static_method.<bool>(&jni_test_class, 'not')
add_byte := jni.static_method.<i8>(&jni_test_class, 'addByte')
next_char := jni.static_method.<u16>(&jni_test_class, 'nextChar')
mul_short := jni.static_method.<i16>(&jni_test_class, 'mulShort')
add_int := jni.static_method.<i32>(&jni_test_class, 'addInt')
add_long := jni.static_method.<i64>(&jni_test_class, 'addLong')
mul_float := jni.static_method.<f32>(&jni_test_class, 'mulFloat')
mul_double := jni.static_method.<f64>(&jni_test_class, 'mulDouble')
mixed := jni.static_method.<f64>(&jni_test_class, 'mixed')
touch := jni.static_method.<jni.Void>(&jni_test_class, 'touch')
counter := jni.static_field.<i32>(&jni_test_class, 'counter')
echo := jni.static_method.<jni.String>(&jni_test_class, 'echo')
concat := jni.static_method.<jni.String>(&jni_test_class, 'concat')
length := jni.static_method.<i32>(&jni_test_class, 'length')
code_point := jni.static_method.<i32>(&jni_test_class, 'codePoint')
make := jni.static_method.<jni.Object>(&jni_test_class, 'make')
make_typed := jni.static_method.<JniTest>(&jni_test_class, 'makeTyped')
nothing := jni.static_method.<jni.String>(&jni_test_class, 'nothing')
new_jni_test := jni.constructor.<JniTest>(&jni_test_class)
get_value := jni.method.<i32>(&jni_test_class, 'getValue')
add_to := jni.method.<i32>(&jni_test_class, 'addTo')
value_field := jni.field.<i32>(&jni_test_class, 'value')
fail := jni.static_method.<i32>(&jni_test_class, 'fail')
range := jni.static_method.<jni.IntArray>(&jni_test_class, 'range')
sum := jni.static_method.<i64>(&jni_test_class, 'sum')
sum_buffer := jni.static_method.<i64>(&jni_test_class, 'sumBuffer')
call_native_add := jni.static_method.<i32>(&jni_test_class, 'callNativeAdd')
call_native_scale := jni.static_method.<f64>(&jni_test_class, 'callNativeScale')
call_native_length := jni.static_method.<i32>(&jni_test_class, 'callNativeLength')
call_native_touch := jni.static_method.<jni.Void>(&jni_test_class, 'callNativeTouch')

fn testsuite_begin() {
	libjvm := jni.find_libjvm() or { panic('no JVM found, install a JDK or set JAVA_HOME: ${err.msg()}') }
	java_home := os.dir(os.dir(os.dir(libjvm)))
	javac := os.join_path(java_home, 'bin', 'javac')
	assert os.is_file(javac), 'no `javac` in "${java_home}", install a JDK'
	classes_dir = os.join_path(os.w_tmp_dir(), 'jni_test_classes_${os.getpid()}')
	source := os.join_path(@code.dir, 'java', 'io', 'w', 'JniTest.java')
	res := os.execute('${javac} -d ${classes_dir} ${source}')
	assert res.exit_code == 0, res.output
	jvm = jni.create_vm(libjvm, ['-Djava.class.path=${classes_dir}', '-Xcheck:jni']) or {
		panic('create_vm: ${err.msg()}')
	}
}

fn testsuite_end() {
	if classes_dir != '' {
		os.rmdir_all(classes_dir) or {}
	}
}

fn test_primitives() {
	env := jvm.env
	assert not_fn.call1(env, false)! == true
	assert add_byte.call2(env, i8(100), i8(27))! == 127
	assert next_char.call1(env, u16(`a`))! == u16(`b`)
	assert mul_short.call2(env, i16(-3), i16(1000))! == -3000
	assert add_int.call2(env, i32(40), i32(2))! == 42
	assert add_long.call2(env, i64(1) << 40, i64(5))! == (i64(1) << 40) + 5
	assert mul_float.call2(env, f32(1.5), f32(-2.0))! == f32(-3.0)
	assert mul_double.call2(env, 0.25, 8.0)! == 2.0
	s := env.string('abc')!
	assert mixed.call6(env, i32(1), f32(0.5), 0.25, i64(10), true, s)! == 15.75
	env.delete(s)
	before := counter.get(env)!
	touch.call0(env)!
	assert counter.get(env)! == before + 1
}

fn test_strings() {
	env := jvm.env
	for text in ['', 'hello', 'nul\x00inside', 'emoji 😀 and ü and 中', 'x'.repeat(1000)] {
		js := env.string(text)!
		back := echo.call1(env, js)!
		got := env.read_string(back)!
		assert got == text
		context.@allocator.free(got.str)
		env.delete(back)
		env.delete(js)
	}
	emoji := env.string('😀')!
	assert length.call1(env, emoji)! == 2
	assert code_point.call2(env, emoji, i32(0))! == 0x1f600
	env.delete(emoji)
	a := env.string('a')!
	b := env.string('ü')!
	ab := concat.call2(env, a, b)!
	got := env.read_string(ab)!
	assert got == 'aü'
	context.@allocator.free(got.str)
	null_string := nothing.call0(env)!
	assert jni.is_nil(null_string)
	env.read_string(null_string) or {
		assert err.code == jni.c_error_jni
	}
}

fn test_objects() {
	env := jvm.env
	frame := env.frame(16)!
	defer {
		frame.free()
	}
	obj := make.call1(env, i32(7))!
	assert !jni.is_nil(obj)
	assert get_value.call0(env, obj)! == 7
	typed := make_typed.call1(env, i32(8))!
	assert add_to.call1(env, typed, i32(2))! == 10
	assert value_field.get(env, typed)! == 8
	made := new_jni_test.call1(env, i32(9))!
	assert get_value.call0(env, made)! == 9
	global := env.global(made)!
	assert env.is_same(global.get(), made)
	global.free(env)
}

fn test_exceptions() {
	env := jvm.env
	msg := env.string('broken')!
	defer {
		env.delete(msg)
	}
	for _ in 0..3 {
		fail.call1(env, msg) or {
			assert err.code == jni.c_error_exception
			assert err.msg() == 'java.lang.IllegalStateException: broken'
		}
		assert !env.has_exception()
		assert add_int.call2(env, i32(1), i32(2))! == 3
	}
	missing := jni.static_method.<i32>(&jni_test_class, 'noSuchMethod')
	missing.call0(env) or {
		assert err.msg().contains('noSuchMethod')
	}
	assert !env.has_exception()
	no_class := jni.class('io/w/NoSuchClass')
	no_class.resolve(env) or {
		assert err.msg().contains('NoSuchClass')
	}
	assert !env.has_exception()
}

fn test_arrays_and_buffers() {
	env := jvm.env
	frame := env.frame(8)!
	defer {
		frame.free()
	}
	arr := range.call1(env, i32(10))!
	assert env.array_length(arr) == 10
	values := [10]i32{}
	env.read_region(arr, 0, 10, &void(&values[0]))!
	assert values[9] == 9
	values[0] = 100
	env.write_region(arr, 0, 1, &void(&values[0]))!
	assert sum.call1(env, arr)! == 145
	elems := env.elements(arr)!
	assert elems.len == 10
	assert elems.byte_size() == 40
	ints := &i32(elems.data)
	ints[1] = 1000
	elems.release()
	assert sum.call1(env, arr)! == 1144
	created := jni.new_array.<jni.IntArray>(env, 3)!
	assert sum.call1(env, created)! == 0
	bytes := [4]u8{1, 2, 3, 4}
	buf := env.new_direct_buffer(&void(&bytes[0]), 4)!
	assert env.direct_buffer_capacity(buf) == 4
	assert env.direct_buffer_address(buf) == &void(&bytes[0])
	assert sum_buffer.call1(env, buf)! == 10
}

fn test_no_local_ref_growth() {
	env := jvm.env
	text := env.string('loop')!
	defer {
		env.delete(text)
	}

	// with `-Xcheck:jni` the JVM warns about growing local refs, without a frame a leak makes the loop fail
	for i in 0..c_loop_count {
		assert add_int.call2(env, i32(i), i32(1))! == i + 1
		assert length.call1(env, text)! == 4
		obj := make.call1(env, i32(i))!
		env.delete(obj)
	}
	env.ensure_capacity(16)!
}

c_loop_count :: $if @backend.vm { 2000 } $else { 100000 } // the VM calls JNI through libffi

native_touch_count := 0

fn native_add(env &jni.Env, cls jni.Class, a i32, b i32) i32 {
	return a + b
}

fn native_scale(env &jni.Env, cls jni.Class, x f64, f f32) f64 {
	return x * f64(f)
}

fn native_length(env &jni.Env, cls jni.Class, s jni.String) i32 {
	text := env.read_string(s) or { return -1 }
	defer {
		context.@allocator.free(text.str)
	}
	return i32(text.len)
}

fn native_touch(env &jni.Env, cls jni.Class) {
	native_touch_count++
}

fn test_natives() {
	// TODO: W's VM can not currently make C callbacks with struct parameters (`jni.Class`, `jni.String`)
	$if @backend.c || @backend.jit {
		env := jvm.env
		jni.register(env, &jni_test_class, [
			jni.native2('nativeAdd', native_add, &void(native_add)),
			jni.native2('nativeScale', native_scale, &void(native_scale)),
			jni.native1('nativeLength', native_length, &void(native_length)),
			jni.native_void0('nativeTouch', native_touch, &void(native_touch)),
		])!
		assert call_native_add.call2(env, i32(20), i32(22))! == 42
		assert call_native_scale.call2(env, 1.5, f32(4.0))! == 6.0
		s := env.string('üx')!
		assert call_native_length.call1(env, s)! == 3
		env.delete(s)
		call_native_touch.call0(env)!
		assert native_touch_count == 1
	}
}

fn attach_and_call(vm &jni.JavaVM) i32 {
	attachment := jni.attach(vm, 'w test thread') or { return -1 }
	defer {
		attachment.detach()
	}
	assert attachment.is_attached_here
	return add_int.call2(attachment.env, i32(2), i32(3)) or { -2 }
}

fn test_attach_from_thread() {
	// the main thread is attached already
	attachment := jni.attach(jvm.vm, 'main')!
	assert !attachment.is_attached_here
	$if @backend.c {
		t := spawn attach_and_call(jvm.vm)
		assert t.wait() == 5
	}
}
