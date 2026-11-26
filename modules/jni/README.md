# `jni`

Calls Java from W and W from Java through the Java Native Interface.
**NOTE** no `jni.h` and no JDK include paths are needed.
`jni` calls the `JNIEnv` and `JavaVM` fn tables via fixed JNI indices, through `@[c_abi]` fn types.

## Bindings

A binding is a module global. It looks up its class (as a global reference) and method id on first use and
store them for faster later lookups.
Calls are one `Call<Type>MethodA` with arguments in a stack array and one `ExceptionCheck`.
The JNI signature comes from W types of the call arguments and return type.
Reference types are a struct with one `ref &void` field and a `jni_class` attribute:

```w
$import jni

@[jni_class: 'java/lang/Integer']
struct Integer {
	ref &void
}

math_class := jni.class('java/lang/Math')
max := jni.static_method.<i32>(&math_class, 'max')
integer_class := jni.class('java/lang/Integer')
value_of := jni.static_method.<Integer>(&integer_class, 'valueOf')
hash_code := jni.method.<i32>(&integer_class, 'hashCode')

fn use_java(env &jni.Env) ! {
	frame := env.frame(8)! // local references valid until `frame.free()` is called
	defer {
		frame.free()
	}
	assert max.call2(env, i32(3), i32(9))! == 9
	n := value_of.call1(env, i32(7))!
	assert hash_code.call0(env, n)! == 7
}
```

`callN` takes `N` arguments (`0` to `6`). An argument or return type of `jni.Object` gives `Ljava/lang/Object;`, so
a method taking a `CharSequence` needs a `CharSequence` type (or `jni.cast.<CharSequence>(x)`).
`jni.Void` is used for `void` methods. `jni.constructor.<T>(&cls)`, `jni.static_field.<T>` and `jni.field.<T>` work the
same way.

*All* calls return a result (`!`). Pending Java exceptions are cleared and returned as a W error with code
`jni.c_error_exception` and the `toString()` version of the exception (`java.lang.IllegalStateException: broken`).

## References, strings and arrays

`jni.Object`, `jni.String`, `jni.Class`, `jni.Throwable`, `jni.ByteBuffer` and the primitive array types
(`jni.IntArray`, ...) are local references. Use `env.delete(x)` to delete a reference.
`env.global(x)!` returns a `jni.Global.<T>` which must be freed with `g.free(env)`.

`env.string(s)!` can be used to produce Java strings from UTF-8 with `NewString`, use `env.read_string(s, a)!` to get
a Java string. Both keep NUL bytes and characters *outside* the BMP (Basic Multilingual Plane).

`jni.new_array.<jni.IntArray>(env, n)!`, `env.read_region`, `env.write_region`, `env.elements(arr)!` (released with
`release()` or `discard()`) and `env.new_direct_buffer(ptr, len)!` is for arrays and buffers.

## Threads and VMs

`jni.attach(vm, name)!` returns the `Env` of the *calling* thread, call `detach()` to detach it.
`jni.env_for_thread(vm)` only uses `GetEnv`.

`jni.create_vm(jni.find_libjvm()!, ['-Djava.class.path=...'])!` creates and start a Java VM in a W program.

## Natives

`jni.register(env, &cls, [jni.native2('add', add, &void(add))])!` registers Java `native` methods with
`RegisterNatives`. Signatures are resolved from W function (`native_voidN` for methods returning `void`).
On the VM a native function can only take primitives and references (`&void`), not `jni.Class` or `jni.String` parameters.

Use attribute `@[jni_export: 'io.example.Foo.bar']` on functions to export as `Java_io_example_Foo_bar` (C backend),
this works for libraries loaded with `System.loadLibrary`, like on Android.

## Android

`jni.android` has `use_app_class_loader` (bindings find app classes on native threads).
Use `run_on_ui_thread` to run methods on the UI thread.
It uses an `UIPost` the Android runtime sets with `set_ui_post`.
