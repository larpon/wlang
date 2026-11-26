// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import strings
$import async.atomic

pub struct ClassBinding {
	name      string // `java/lang/String` form
	is_system bool
	ref       &void
}

// class returns a binding to Java class `name` (e.g. `android/widget/Toast` form).
// The class is looked up on first use with the class loader of `set_class_loader` if one is set.
pub fn class(name string) ClassBinding {
	return ClassBinding{
		name: name
	}
}

// system_class returns a binding to Java class `name`, looked up with `FindClass`.
pub fn system_class(name string) ClassBinding {
	return ClassBinding{
		name:      name
		is_system: true
	}
}

// StaticMethod is a binding to a static Java method returning `R`.
pub struct StaticMethod.<$R> {
	class &ClassBinding
	name  string
	id    &void
}

// Method is a binding to a Java instance method returning `R`.
pub struct Method.<$R> {
	class &ClassBinding
	name  string
	id    &void
}

// Constructor is a binding to a Java constructor making an `R`.
pub struct Constructor.<$R> {
	class &ClassBinding
	id    &void
}

// StaticField is a binding to a static Java field of type `T`.
pub struct StaticField.<$T> {
	class &ClassBinding
	name  string
	id    &void
}

// Field is a binding to a Java instance field of type `T`.
pub struct Field.<$T> {
	class &ClassBinding
	name  string
	id    &void
}

// static_method returns a binding to static method `name` of `c` returning `R`.
// The signature comes from the argument types of its calls and `R`.
pub fn static_method.<$R>(c &ClassBinding, name string) StaticMethod.<R> {
	return StaticMethod.<R>{
		class: c
		name:  name
	}
}

// method returns a binding to instance method `name` of `c` returning `R`.
// The signature comes from the argument types of its calls and `R`.
pub fn method.<$R>(c &ClassBinding, name string) Method.<R> {
	return Method.<R>{
		class: c
		name:  name
	}
}

// constructor returns a binding to a constructor of `c` making an `R`.
pub fn constructor.<$R>(c &ClassBinding) Constructor.<R> {
	return Constructor.<R>{
		class: c
	}
}

// static_field returns a binding to static field `name` of `c` with type `T`.
pub fn static_field.<$T>(c &ClassBinding, name string) StaticField.<T> {
	return StaticField.<T>{
		class: c
		name:  name
	}
}

// field returns a binding to instance field `name` of `c` with type `T`.
pub fn field.<$T>(c &ClassBinding, name string) Field.<T> {
	return Field.<T>{
		class: c
		name:  name
	}
}

// resolve returns the global reference of class `c`. `c` is looked up on first use.
pub fn (c &ClassBinding) resolve(env &Env) !&void {
	ref := atomic.load_ptr(&void(&c.ref))
	if ref != nil {
		return ref
	}
	local := if c.is_system { env.find_system_class(c.name)! } else { env.find_class(c.name)! }
	global := FnP_p(fn_at(env, 21))(env, local.ref)
	FnV_p(fn_at(env, 23))(env, local.ref)
	if global == nil {
		return error('jni: NewGlobalRef of class `${c.name}` failed'@error, code: c_error_jni)
	}
	expected := &void(nil)
	if !atomic.compare_exchange_strong_ptr(&void(&c.ref), &void(&expected), isize(global)) {
		// another thread was first
		FnV_p(fn_at(env, 22))(env, global)
		return expected
	}
	return global
}

// free deletes the global reference of class `c`. Bindings of `c` should NOT be used after a call to this method.
pub fn (c &ClassBinding) free(env &Env) {
	if c.ref != nil {
		FnV_p(fn_at(env, 22))(env, c.ref)
		c.ref = nil
	}
}

// find_system_class returns class `name` (`java/lang/String` form) found with `FindClass`.
pub fn (env &Env) find_system_class(name string) !Class {
	cname := c_string(name, context.temp_allocator)
	ref := FnP_p(fn_at(env, 6))(env, cname)
	if ref == nil {
		env.check() or { return error('jni: class `${name}` not found: ${err.msg()}'@error, code: c_error_jni) }
		return error('jni: class `${name}` not found'@error, code: c_error_jni)
	}
	return Class{
		ref: ref
	}
}

class_loader := &void(nil)
class_loader_class := system_class('java/lang/ClassLoader')
class_loader_load_class := method.<Class>(&class_loader_class, 'loadClass')

// set_class_loader makes `ClassBinding`s and `find_class` load classes with `loader` (a `java.lang.ClassLoader`).
// On Android `FindClass` of a native thread only finds system classes.
pub fn set_class_loader(env &Env, loader Object) ! {
	g := FnP_p(fn_at(env, 21))(env, loader.ref)
	if g == nil {
		return error('jni: NewGlobalRef of class loader failed', code: c_error_jni)
	}
	old := atomic.exchange_ptr(&void(&class_loader), g)
	if old != nil {
		FnV_p(fn_at(env, 22))(env, old)
	}
}

// find_class returns class `name` (`java/lang/String` form), loaded with the loader of `set_class_loader`.
pub fn (env &Env) find_class(name string) !Class {
	loader := atomic.load_ptr(&void(&class_loader))
	if loader == nil {
		return env.find_system_class(name)
	}
	// `ClassLoader.loadClass` takes `java.lang.String` form
	dotted := name.replace('/', '.', context.temp_allocator)
	jname := env.string(dotted)!
	defer {
		env.delete(jname)
	}
	return class_loader_load_class.call1(env, Object{ref: loader}, jname)
}

c_class_attr_prefix :: 'jni_class: '

// type_code returns the JNI type letter code of primitive `T` (or attribute `jni_class` of reference type `T`).
fn type_code.<$T>() string {
	$if $typeof(T).name == 'bool' {
		return 'Z'
	} $else $if $typeof(T).name == 'i8' {
		return 'B'
	} $else $if $typeof(T).name == 'u16' {
		return 'C'
	} $else $if $typeof(T).name == 'i16' {
		return 'S'
	} $else $if $typeof(T).name == 'i32' || $typeof(T).name == 'int' {
		return 'I'
	} $else $if $typeof(T).name == 'i64' {
		return 'J'
	} $else $if $typeof(T).name == 'f32' {
		return 'F'
	} $else $if $typeof(T).name == 'f64' {
		return 'D'
	} $else $if $typeof(T).kind == .struct {
		attrs :: $typeof(T).attributes
		for attr in attrs {
			if attr.starts_with(c_class_attr_prefix) {
				return attr
			}
		}
		panic('jni: type `${$typeof(T).name}` has no `@[jni_class: ...]` attribute')
	} $else {
		$error('jni: unsupported type, use `bool`, `i8`, `u16`, `i16`, `i32`, `i64`, `f32`, `f64` or a reference type')
		return ''
	}
}

// write_type_code writes the descriptor of `code` (a `type_code` result) to `sb`.
fn write_type_code(sb strings.Builder, code string) {
	if code.len == 1 {
		sb.write_string(code)
		return
	}
	start := u32(c_class_attr_prefix.len)
	is_array := code[start] == `[`
	is_primitive := code.len == start + 1
	if !is_array && !is_primitive {
		sb.write_byte(`L`)
	}
	for i in start..code.len {
		sb.write_byte(code[i])
	}
	if !is_array && !is_primitive {
		sb.write_byte(`;`)
	}
}

// signature returns a NUL terminated JNI method descriptor of parameter type codes `params` and return type code `ret`.
fn signature(params []string, ret string, a mem.Allocator) string {
	sb := strings.new_builder(64, a)
	sb.write_byte(`(`)
	for code in params {
		write_type_code(sb, code)
	}
	sb.write_byte(`)`)
	write_type_code(sb, ret)
	sb.write_byte(0)
	return string{
		str: sb.data
		len: u32(sb.len - 1)
	}
}

// resolve_method returns method `name` with descriptor `sig` of class `c` stored in `slot`.
fn resolve_method(env &Env, c &ClassBinding, name string, sig string, is_static bool, slot &void) !&void {
	cls := c.resolve(env)!
	cname := c_string(name, context.temp_allocator)
	id := FnP_ppp(fn_at(env, if is_static { 113 } else { 33 }))(env, cls, cname, &void(sig.str))
	if id == nil {
		env.check() or {
			return error('jni: method `${c.name}.${name}${sig}` not found: ${err.msg()}'@error, code: c_error_jni)
		}
		return error('jni: method `${c.name}.${name}${sig}` not found'@error, code: c_error_jni)
	}
	atomic.store_ptr(slot, id)
	return id
}

// resolve_field returns field `name` with descriptor `code` of class `c` stored in `slot`.
fn resolve_field(env &Env, c &ClassBinding, name string, code string, is_static bool, slot &void) !&void {
	cls := c.resolve(env)!
	cname := c_string(name, context.temp_allocator)
	sb := strings.new_builder(64, context.temp_allocator)
	write_type_code(sb, code)
	sb.write_byte(0)
	id := FnP_ppp(fn_at(env, if is_static { 144 } else { 94 }))(env, cls, cname, &void(sb.data))
	if id == nil {
		env.check() or { return error('jni: field `${c.name}.${name}` not found: ${err.msg()}'@error, code: c_error_jni) }
		return error('jni: field `${c.name}.${name}` not found'@error, code: c_error_jni)
	}
	atomic.store_ptr(slot, id)
	return id
}

// store_value writes `x` to `jvalue` slot `slot`.
@[inline]
fn store_value(slot &u64, x $T) {
	$if $typeof(T).name == 'bool' {
		*&u8(slot) = if x { u8(1) } else { u8(0) }
	} $else $if $typeof(T).kind == .struct {
		p := &&void(slot)
		*p = x.ref
	} $else {
		*&T(slot) = x
	}
}

// call_method calls method `id` of `target` with `jvalue`s `args` and returns its result. `base` is the index of
// `CallObjectMethodA` (`36`) or `CallStaticObjectMethodA` (`116`).
@[inline]
fn call_method.<$R>(env &Env, base int, target &void, id &void, args &void) !R {
	$if $typeof(R).name == 'bool' {
		r := FnZ_ppp(fn_at(env, base + 3))(env, target, id, args)
		env.check()!
		return r != 0
	} $else $if $typeof(R).name == 'i8' {
		r := FnB_ppp(fn_at(env, base + 6))(env, target, id, args)
		env.check()!
		return r
	} $else $if $typeof(R).name == 'u16' {
		r := FnC_ppp(fn_at(env, base + 9))(env, target, id, args)
		env.check()!
		return r
	} $else $if $typeof(R).name == 'i16' {
		r := FnS_ppp(fn_at(env, base + 12))(env, target, id, args)
		env.check()!
		return r
	} $else $if $typeof(R).name == 'i32' || $typeof(R).name == 'int' {
		r := FnI_ppp(fn_at(env, base + 15))(env, target, id, args)
		env.check()!
		return r
	} $else $if $typeof(R).name == 'i64' {
		r := FnL_ppp(fn_at(env, base + 18))(env, target, id, args)
		env.check()!
		return r
	} $else $if $typeof(R).name == 'f32' {
		r := FnF_ppp(fn_at(env, base + 21))(env, target, id, args)
		env.check()!
		return r
	} $else $if $typeof(R).name == 'f64' {
		r := FnD_ppp(fn_at(env, base + 24))(env, target, id, args)
		env.check()!
		return r
	} $else $if $typeof(R).kind == .struct && $typeof(R).size == 0 {
		FnV_ppp(fn_at(env, base + 27))(env, target, id, args)
		env.check()!
		return R{}
	} $else {
		r := FnP_ppp(fn_at(env, base))(env, target, id, args)
		env.check()!
		return R{
			ref: r
		}
	}
}

// get returns the value of static field `f`.
pub fn (f &StaticField.<$T>) get(env &Env) !T {
	id := atomic.load_ptr(&void(&f.id))
	if id == nil {
		id = resolve_field(env, f.class, f.name, type_code.<T>(), true, &void(&f.id))!
	}
	return get_field.<T>(env, 145, f.class.ref, id)
}

// get returns the value of field `f` of `obj`.
pub fn (f &Field.<$T>) get(env &Env, obj $O) !T {
	id := atomic.load_ptr(&void(&f.id))
	if id == nil {
		id = resolve_field(env, f.class, f.name, type_code.<T>(), false, &void(&f.id))!
	}
	return get_field.<T>(env, 95, obj.ref, id)
}

// get_field returns field `id` of `target`. `base` is the index of `GetObjectField` (`95`) or `GetStaticObjectField`
// (`145`).
fn get_field.<$T>(env &Env, base int, target &void, id &void) !T {
	$if $typeof(T).name == 'bool' {
		r := FnZ_pp(fn_at(env, base + 1))(env, target, id)
		env.check()!
		return r != 0
	} $else $if $typeof(T).name == 'i32' || $typeof(T).name == 'int' {
		r := FnI_pp(fn_at(env, base + 5))(env, target, id)
		env.check()!
		return r
	} $else $if $typeof(T).name == 'i64' {
		r := FnL_pp(fn_at(env, base + 6))(env, target, id)
		env.check()!
		return r
	} $else $if $typeof(T).kind == .struct {
		r := FnP_pp(fn_at(env, base))(env, target, id)
		env.check()!
		return T{
			ref: r
		}
	} $else {
		$error('jni: fields support `bool`, `i32`, `i64` and reference types')
		return T{}
	}
}

// call0 calls static method `m` with no arguments.
pub fn (m &StaticMethod.<$R>) call0(env &Env) !R {
	args := [1]u64{}
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([]string{}, type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, true, &void(&m.id))!
	}
	return call_method.<R>(env, 116, m.class.ref, id, nil)
}

// call0 calls method `m` of `obj` with no arguments.
pub fn (m &Method.<$R>) call0(env &Env, obj $O) !R {
	args := [1]u64{}
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([]string{}, type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, false, &void(&m.id))!
	}
	return call_method.<R>(env, 36, obj.ref, id, nil)
}

// call0 returns a new object made by constructor `m` with no arguments.
pub fn (m &Constructor.<$R>) call0(env &Env) !R {
	args := [1]u64{}
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([]string{}, 'V', context.temp_allocator)
		id = resolve_method(env, m.class, '<init>', sig, false, &void(&m.id))!
	}
	r := FnP_ppp(fn_at(env, 30))(env, m.class.ref, id, nil)
	env.check()!
	return R{
		ref: r
	}
}

// call1 calls static method `m` with argument `a`.
pub fn (m &StaticMethod.<$R>) call1(env &Env, a $A) !R {
	args := [1]u64{}
	store_value(&args[0], a)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>()], type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, true, &void(&m.id))!
	}
	return call_method.<R>(env, 116, m.class.ref, id, &void(&args[0]))
}

// call1 calls method `m` of `obj` with argument `a`.
pub fn (m &Method.<$R>) call1(env &Env, obj $O, a $A) !R {
	args := [1]u64{}
	store_value(&args[0], a)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>()], type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, false, &void(&m.id))!
	}
	return call_method.<R>(env, 36, obj.ref, id, &void(&args[0]))
}

// call1 returns a new object made by constructor `m` with argument `a`.
pub fn (m &Constructor.<$R>) call1(env &Env, a $A) !R {
	args := [1]u64{}
	store_value(&args[0], a)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>()], 'V', context.temp_allocator)
		id = resolve_method(env, m.class, '<init>', sig, false, &void(&m.id))!
	}
	r := FnP_ppp(fn_at(env, 30))(env, m.class.ref, id, &void(&args[0]))
	env.check()!
	return R{
		ref: r
	}
}

// call2 calls static method `m` with arguments `a`, `b`.
pub fn (m &StaticMethod.<$R>) call2(env &Env, a $A, b $B) !R {
	args := [2]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>()], type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, true, &void(&m.id))!
	}
	return call_method.<R>(env, 116, m.class.ref, id, &void(&args[0]))
}

// call2 calls method `m` of `obj` with arguments `a`, `b`.
pub fn (m &Method.<$R>) call2(env &Env, obj $O, a $A, b $B) !R {
	args := [2]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>()], type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, false, &void(&m.id))!
	}
	return call_method.<R>(env, 36, obj.ref, id, &void(&args[0]))
}

// call2 returns a new object made by constructor `m` with arguments `a`, `b`.
pub fn (m &Constructor.<$R>) call2(env &Env, a $A, b $B) !R {
	args := [2]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>()], 'V', context.temp_allocator)
		id = resolve_method(env, m.class, '<init>', sig, false, &void(&m.id))!
	}
	r := FnP_ppp(fn_at(env, 30))(env, m.class.ref, id, &void(&args[0]))
	env.check()!
	return R{
		ref: r
	}
}

// call3 calls static method `m` with arguments `a`, `b`, `c`.
pub fn (m &StaticMethod.<$R>) call3(env &Env, a $A, b $B, c $C) !R {
	args := [3]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	store_value(&args[2], c)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>(), type_code.<C>()], type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, true, &void(&m.id))!
	}
	return call_method.<R>(env, 116, m.class.ref, id, &void(&args[0]))
}

// call3 calls method `m` of `obj` with arguments `a`, `b`, `c`.
pub fn (m &Method.<$R>) call3(env &Env, obj $O, a $A, b $B, c $C) !R {
	args := [3]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	store_value(&args[2], c)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>(), type_code.<C>()], type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, false, &void(&m.id))!
	}
	return call_method.<R>(env, 36, obj.ref, id, &void(&args[0]))
}

// call3 returns a new object made by constructor `m` with arguments `a`, `b`, `c`.
pub fn (m &Constructor.<$R>) call3(env &Env, a $A, b $B, c $C) !R {
	args := [3]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	store_value(&args[2], c)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>(), type_code.<C>()], 'V', context.temp_allocator)
		id = resolve_method(env, m.class, '<init>', sig, false, &void(&m.id))!
	}
	r := FnP_ppp(fn_at(env, 30))(env, m.class.ref, id, &void(&args[0]))
	env.check()!
	return R{
		ref: r
	}
}

// call4 calls static method `m` with arguments `a`, `b`, `c`, `d`.
pub fn (m &StaticMethod.<$R>) call4(env &Env, a $A, b $B, c $C, d $D) !R {
	args := [4]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	store_value(&args[2], c)
	store_value(&args[3], d)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>()], type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, true, &void(&m.id))!
	}
	return call_method.<R>(env, 116, m.class.ref, id, &void(&args[0]))
}

// call4 calls method `m` of `obj` with arguments `a`, `b`, `c`, `d`.
pub fn (m &Method.<$R>) call4(env &Env, obj $O, a $A, b $B, c $C, d $D) !R {
	args := [4]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	store_value(&args[2], c)
	store_value(&args[3], d)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>()], type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, false, &void(&m.id))!
	}
	return call_method.<R>(env, 36, obj.ref, id, &void(&args[0]))
}

// call4 returns a new object made by constructor `m` with arguments `a`, `b`, `c`, `d`.
pub fn (m &Constructor.<$R>) call4(env &Env, a $A, b $B, c $C, d $D) !R {
	args := [4]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	store_value(&args[2], c)
	store_value(&args[3], d)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>()], 'V', context.temp_allocator)
		id = resolve_method(env, m.class, '<init>', sig, false, &void(&m.id))!
	}
	r := FnP_ppp(fn_at(env, 30))(env, m.class.ref, id, &void(&args[0]))
	env.check()!
	return R{
		ref: r
	}
}

// call5 calls static method `m` with arguments `a`, `b`, `c`, `d`, `e`.
pub fn (m &StaticMethod.<$R>) call5(env &Env, a $A, b $B, c $C, d $D, e $E) !R {
	args := [5]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	store_value(&args[2], c)
	store_value(&args[3], d)
	store_value(&args[4], e)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>(), type_code.<E>()], type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, true, &void(&m.id))!
	}
	return call_method.<R>(env, 116, m.class.ref, id, &void(&args[0]))
}

// call5 calls method `m` of `obj` with arguments `a`, `b`, `c`, `d`, `e`.
pub fn (m &Method.<$R>) call5(env &Env, obj $O, a $A, b $B, c $C, d $D, e $E) !R {
	args := [5]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	store_value(&args[2], c)
	store_value(&args[3], d)
	store_value(&args[4], e)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>(), type_code.<E>()], type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, false, &void(&m.id))!
	}
	return call_method.<R>(env, 36, obj.ref, id, &void(&args[0]))
}

// call5 returns a new object made by constructor `m` with arguments `a`, `b`, `c`, `d`, `e`.
pub fn (m &Constructor.<$R>) call5(env &Env, a $A, b $B, c $C, d $D, e $E) !R {
	args := [5]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	store_value(&args[2], c)
	store_value(&args[3], d)
	store_value(&args[4], e)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>(), type_code.<E>()], 'V', context.temp_allocator)
		id = resolve_method(env, m.class, '<init>', sig, false, &void(&m.id))!
	}
	r := FnP_ppp(fn_at(env, 30))(env, m.class.ref, id, &void(&args[0]))
	env.check()!
	return R{
		ref: r
	}
}

// call6 calls static method `m` with arguments `a`, `b`, `c`, `d`, `e`, `f`.
pub fn (m &StaticMethod.<$R>) call6(env &Env, a $A, b $B, c $C, d $D, e $E, f $F) !R {
	args := [6]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	store_value(&args[2], c)
	store_value(&args[3], d)
	store_value(&args[4], e)
	store_value(&args[5], f)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>(), type_code.<E>(), type_code.<F>()], type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, true, &void(&m.id))!
	}
	return call_method.<R>(env, 116, m.class.ref, id, &void(&args[0]))
}

// call6 calls method `m` of `obj` with arguments `a`, `b`, `c`, `d`, `e`, `f`.
pub fn (m &Method.<$R>) call6(env &Env, obj $O, a $A, b $B, c $C, d $D, e $E, f $F) !R {
	args := [6]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	store_value(&args[2], c)
	store_value(&args[3], d)
	store_value(&args[4], e)
	store_value(&args[5], f)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>(), type_code.<E>(), type_code.<F>()], type_code.<R>(), context.temp_allocator)
		id = resolve_method(env, m.class, m.name, sig, false, &void(&m.id))!
	}
	return call_method.<R>(env, 36, obj.ref, id, &void(&args[0]))
}

// call6 returns a new object made by constructor `m` with arguments `a`, `b`, `c`, `d`, `e`, `f`.
pub fn (m &Constructor.<$R>) call6(env &Env, a $A, b $B, c $C, d $D, e $E, f $F) !R {
	args := [6]u64{}
	store_value(&args[0], a)
	store_value(&args[1], b)
	store_value(&args[2], c)
	store_value(&args[3], d)
	store_value(&args[4], e)
	store_value(&args[5], f)
	id := atomic.load_ptr(&void(&m.id))
	if id == nil {
		sig := signature([type_code.<A>(), type_code.<B>(), type_code.<C>(), type_code.<D>(), type_code.<E>(), type_code.<F>()], 'V', context.temp_allocator)
		id = resolve_method(env, m.class, '<init>', sig, false, &void(&m.id))!
	}
	r := FnP_ppp(fn_at(env, 30))(env, m.class.ref, id, &void(&args[0]))
	env.check()!
	return R{
		ref: r
	}
}
