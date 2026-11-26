// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// array_kind returns the index of primitive array type `A` in the JNI fn table groups (`boolean` is `0`, `double` is `7`).
fn array_kind.<$A>() int {
	code := type_code.<A>()
	if code.len != c_class_attr_prefix.len + 2 || code[c_class_attr_prefix.len] != `[` {
		panic('jni: `${$typeof(A).name}` is not a primitive array type')
	}
	return match code[code.len - 1] {
		`Z` { 0 }
		`B` { 1 }
		`C` { 2 }
		`S` { 3 }
		`I` { 4 }
		`J` { 5 }
		`F` { 6 }
		else { 7 }
	}
}

// element_size returns the byte size of an element of primitive array kind `kind`.
fn element_size(kind int) int {
	return match kind {
		0, 1 { 1 }
		2, 3 { 2 }
		4, 6 { 4 }
		else { 8 }
	}
}

// new_array returns a new Java primitive array of type `A` (`IntArray`, ...) with `len` zero elements.
pub fn new_array.<$A>(env &Env, len int) !A {
	ref := FnP_i(fn_at(env, 175 + array_kind.<A>()))(env, i32(len))
	if ref == nil {
		env.check()!
		return error('jni: new array failed', code: c_error_jni)
	}
	return A{
		ref: ref
	}
}

// array_length returns the element count of Java array `arr`.
pub fn (env &Env) array_length(arr $A) int {
	return int(FnI_p(fn_at(env, 171))(env, arr.ref))
}

// read_region copies `len` elements of primitive array `arr` from index `start` to `dst`.
pub fn (env &Env) read_region(arr $A, start int, len int, dst &void) ! {
	FnV_piip(fn_at(env, 199 + array_kind.<A>()))(env, arr.ref, i32(start), i32(len), dst)
	env.check()!
}

// write_region copies `len` elements from `src` to primitive array `arr` at index `start`.
pub fn (env &Env) write_region(arr $A, start int, len int, src &void) ! {
	FnV_piip(fn_at(env, 207 + array_kind.<A>()))(env, arr.ref, i32(start), i32(len), src)
	env.check()!
}

// ArrayElements are the elements of a Java primitive array, made by `Env.elements`.
pub struct ArrayElements {
	env  &Env
	arr  &void
	kind int
	data &void // first element
	len  int
}

// elements returns the elements of primitive array `arr`, a pointer to the array or a copy. `ArrayElements.release`
// writes changes back.
pub fn (env &Env) elements(arr $A) !ArrayElements {
	kind := array_kind.<A>()
	data := FnP_pp(fn_at(env, 183 + kind))(env, arr.ref, nil)
	if data == nil {
		env.check()!
		return error('jni: Get<Type>ArrayElements failed', code: c_error_jni)
	}
	return ArrayElements{
		env:  env
		arr:  arr.ref
		kind: kind
		data: data
		len:  int(FnI_p(fn_at(env, 171))(env, arr.ref))
	}
}

// release writes changes of `e` back to the Java array and frees `e`.
pub fn (e &ArrayElements) release() {
	FnV_ppi(fn_at(e.env, 191 + e.kind))(e.env, e.arr, e.data, 0)
	e.data = nil
}

// discard frees `e` without writing changes back.
pub fn (e &ArrayElements) discard() {
	FnV_ppi(fn_at(e.env, 191 + e.kind))(e.env, e.arr, e.data, c_abort)
	e.data = nil
}

// byte_size returns the size of the elements of `e` in bytes.
pub fn (e &ArrayElements) byte_size() int {
	return e.len * element_size(e.kind)
}

// new_direct_buffer returns a new direct `java.nio.ByteBuffer` over `len` bytes at `data`. The memory must stay
// valid while Java uses the buffer.
pub fn (env &Env) new_direct_buffer(data &void, len i64) !ByteBuffer {
	ref := FnP_pl(fn_at(env, 229))(env, data, len)
	if ref == nil {
		env.check()!
		return error('jni: NewDirectByteBuffer failed', code: c_error_jni)
	}
	return ByteBuffer{
		ref: ref
	}
}

// direct_buffer_address returns the memory address of direct buffer `b`, or `nil` if `b` is not direct.
pub fn (env &Env) direct_buffer_address(b ByteBuffer) &void {
	return FnP_p(fn_at(env, 230))(env, b.ref)
}

// direct_buffer_capacity returns byte size of direct buffer `b`, or `-1` if `b` is not direct.
pub fn (env &Env) direct_buffer_capacity(b ByteBuffer) i64 {
	return FnL_p(fn_at(env, 231))(env, b.ref)
}
