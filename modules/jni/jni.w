// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

pub c_version_1_6 :: i32(0x00010006) // `JNI_VERSION_1_6`
pub c_version_1_8 :: i32(0x00010008) // `JNI_VERSION_1_8`
pub c_ok :: i32(0) // `JNI_OK`
pub c_err_detached :: i32(-2) // `JNI_EDETACHED`, thread not attached to the VM
pub c_commit :: i32(1) // `JNI_COMMIT`, copy back array elements and keep the buffer
pub c_abort :: i32(2) // `JNI_ABORT`, free array elements without copying back
pub c_error_exception :: 1 // `err.code` of a Java exception
pub c_error_jni :: 2 // `err.code` of failed JNI call

// Env is a `JNIEnv`.
// NOTE: Env is not thread safe so only use it on the thread it was created from
pub struct Env {
	functions &void
}

// JavaVM is a `JavaVM`.
// NOTE: thread safe to use on all threads
pub struct JavaVM {
	functions &void
}

// Object is a local reference to a `java.lang.Object`.
@[jni_class: 'java/lang/Object']
pub struct Object {
	ref &void
}

// Class is a local reference to a `java.lang.Class`.
@[jni_class: 'java/lang/Class']
pub struct Class {
	ref &void
}

// String is a local reference to a `java.lang.String`.
@[jni_class: 'java/lang/String']
pub struct String {
	ref &void
}

// Throwable is a local reference to a `java.lang.Throwable`.
@[jni_class: 'java/lang/Throwable']
pub struct Throwable {
	ref &void
}

// ByteBuffer is a local reference to a `java.nio.ByteBuffer`.
@[jni_class: 'java/nio/ByteBuffer']
pub struct ByteBuffer {
	ref &void
}

// ObjectArray is a local reference to a `java.lang.Object[]`.
@[jni_class: '[Ljava/lang/Object;']
pub struct ObjectArray {
	ref &void
}

// BooleanArray is a local reference to a `boolean[]`.
@[jni_class: '[Z']
pub struct BooleanArray {
	ref &void
}

// ByteArray is a local reference to a `byte[]`.
@[jni_class: '[B']
pub struct ByteArray {
	ref &void
}

// CharArray is a local reference to a `char[]`.
@[jni_class: '[C']
pub struct CharArray {
	ref &void
}

// ShortArray is a local reference to a `short[]`.
@[jni_class: '[S']
pub struct ShortArray {
	ref &void
}

// IntArray is a local reference to an `int[]`.
@[jni_class: '[I']
pub struct IntArray {
	ref &void
}

// LongArray is a local reference to a `long[]`.
@[jni_class: '[J']
pub struct LongArray {
	ref &void
}

// FloatArray is a local reference to a `float[]`.
@[jni_class: '[F']
pub struct FloatArray {
	ref &void
}

// DoubleArray is a local reference to a `double[]`.
@[jni_class: '[D']
pub struct DoubleArray {
	ref &void
}

// Void is the return type of bindings to Java methods returning `void`.
@[jni_class: 'V']
pub struct Void {}

// Global is a thread safe global reference to a `T`, valid until `free`.
pub struct Global.<$T> {
	ref &void
}

// get returns a local view of `g` of type `T`. It is valid while `g` is.
pub fn (g &Global.<$T>) get() T {
	return T{
		ref: g.ref
	}
}

// free deletes global reference `g`.
pub fn (g &Global.<$T>) free(env &Env) {
	if g.ref != nil {
		FnV_p(fn_at(env, 22))(env, g.ref)
		g.ref = nil
	}
}

// object returns reference `x` of any reference type as an `Object`.
pub fn object(x $T) Object {
	return Object{
		ref: x.ref
	}
}

// cast returns reference `x` as reference type `R`. Java does not check the cast.
pub fn cast.<$R>(x $T) R {
	return R{
		ref: x.ref
	}
}

// is_nil returns `true` if `x` is a `null` reference.
pub fn is_nil(x $T) bool {
	return x.ref == nil
}

// global returns a new global reference to `x`.
pub fn (env &Env) global(x $T) !Global.<T> {
	ref := FnP_p(fn_at(env, 21))(env, x.ref)
	if ref == nil && x.ref != nil {
		return error('jni: NewGlobalRef failed', code: c_error_jni)
	}
	return Global.<T>{
		ref: ref
	}
}

// delete deletes local reference `x`.
pub fn (env &Env) delete(x $T) {
	if x.ref != nil {
		FnV_p(fn_at(env, 23))(env, x.ref)
	}
}

// is_same returns `true` if `x` and `y` refer to the same Java object.
pub fn (env &Env) is_same(x $T, y $U) bool {
	return FnZ_pp(fn_at(env, 24))(env, x.ref, y.ref) != 0
}

// version returns the JNI version of `env`.
pub fn (env &Env) version() i32 {
	return FnI_(fn_at(env, 4))(env)
}

// java_vm returns the `JavaVM` of `env`.
pub fn (env &Env) java_vm() !&JavaVM {
	vm := &JavaVM(nil)
	if FnI_p(fn_at(env, 219))(env, &void(&vm)) != c_ok {
		return error('jni: GetJavaVM failed', code: c_error_jni)
	}
	return vm
}

// ensure_capacity makes sure at least `n` more local references can be made in the current frame.
pub fn (env &Env) ensure_capacity(n int) ! {
	if FnI_i(fn_at(env, 26))(env, i32(n)) != c_ok {
		env.check()!
		return error('jni: EnsureLocalCapacity(${n}) failed'@error, code: c_error_jni)
	}
}

// Frame is a local reference frame, made by `Env.frame`.
pub struct Frame {
	env &Env
}

// frame pushes a local reference frame with room for at least `n` local references. Local references made until
// `Frame.free` are deleted by it.
pub fn (env &Env) frame(n int) !Frame {
	if FnI_i(fn_at(env, 19))(env, i32(n)) != c_ok {
		env.check()!
		return error('jni: PushLocalFrame(${n}) failed'@error, code: c_error_jni)
	}
	return Frame{
		env: env
	}
}

// free pops frame `f` and deletes all its local references.
pub fn (f &Frame) free() {
	FnP_p(fn_at(f.env, 20))(f.env, nil)
}

// free_except pops frame `f` and returns `x` as a local reference of the frame below.
pub fn (f &Frame) free_except(x $T) T {
	return T{
		ref: FnP_p(fn_at(f.env, 20))(f.env, x.ref)
	}
}

// has_exception returns `true` if a Java exception is pending.
pub fn (env &Env) has_exception() bool {
	return FnZ_(fn_at(env, 228))(env) != 0
}

// check returns a pending Java exception as an error and clears it. The error message is `Throwable.toString()`
// of the exception.
@[inline]
pub fn (env &Env) check() ! {
	if FnZ_(fn_at(env, 228))(env) != 0 {
		return env.exception_error()
	}
}

// exception_error clears the pending exception and returns it as an error.
fn (env &Env) exception_error() ! {
	throwable := FnP_(fn_at(env, 15))(env)
	FnV_(fn_at(env, 17))(env)
	defer {
		FnV_p(fn_at(env, 23))(env, throwable)
	}
	text := throwable_to_string.call0(env, Throwable{ref: throwable}) or {
		return error('jni: Java exception (toString failed)', code: c_error_exception)
	}
	defer {
		FnV_p(fn_at(env, 23))(env, text.ref)
	}
	message := env.read_string(text, context.error_allocator) or {
		return error('jni: Java exception (unreadable message)', code: c_error_exception)
	}
	return error(message, code: c_error_exception)
}

throwable_class := system_class('java/lang/Throwable')
throwable_to_string := method.<String>(&throwable_class, 'toString')

// throw_new throws a new Java exception of class `class_name` with `message`.
// throw returns after the throw in Java land the exception is then pending until the native method returns to Java.
pub fn (env &Env) throw_new(class_name string, message string) ! {
	name := c_string(class_name, context.temp_allocator)
	cls := FnP_p(fn_at(env, 6))(env, name)
	if cls == nil {
		env.check()!
		return error('jni: class `${class_name}` not found'@error, code: c_error_jni)
	}
	defer {
		FnV_p(fn_at(env, 23))(env, cls)
	}
	text := c_string(message, context.temp_allocator)
	if FnI_pp(fn_at(env, 14))(env, cls, text) != c_ok {
		return error('jni: ThrowNew failed', code: c_error_jni)
	}
}

// c_string returns a NUL terminated copy of `s`.
fn c_string(s string, a mem.Allocator) &u8 {
	buf := &u8(a.alloc(u64(s.len) + 1))
	if s.len > 0 {
		mem.memcpy(&void(buf), &void(s.str), isize(s.len))
	}
	buf[s.len] = 0
	return buf
}

$load './c_call.w'

$load './string.w'

$load './binding.w'

$load './array.w'

$load './vm.w'

$load './native.w'
