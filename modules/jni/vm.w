// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os
$import dl

// env_for_thread returns the `Env` of the calling thread, or `none` if the thread is not attached to `vm`.
pub fn env_for_thread(vm &JavaVM) ?&Env {
	env := &Env(nil)
	if FnI_pi(fn_at(vm, 6))(vm, &void(&env), c_version_1_6) != c_ok {
		return none
	}
	return env
}

// Attachment is `Env` of a thread attached to a `JavaVM` (see `attach`).
pub struct Attachment {
	vm               &JavaVM
	env              &Env
	is_attached_here bool
}

// attach returns the attachment and `Env` of the calling thread.
// attach attaches the thread to `vm` as `name` if not already attached.
// See also: `Attachment.detach`
pub fn attach(vm &JavaVM, name string) !Attachment {
	if env := env_for_thread(vm) {
		return Attachment{
			vm:  vm
			env: env
		}
	}
	// `JavaVMAttachArgs` is `{jint version; char* name; jobject group}`
	args := [3]u64{}
	*&i32(&args[0]) = c_version_1_6
	cname := c_string(name, context.temp_allocator)
	p := &&void(&args[1])
	*p = &void(cname)
	env := &Env(nil)
	if FnI_pp(fn_at(vm, 4))(vm, &void(&env), &void(&args[0])) != c_ok {
		return error('jni: AttachCurrentThread failed', code: c_error_jni)
	}
	return Attachment{
		vm:               vm
		env:              env
		is_attached_here: true
	}
}

// detach detaches the thread of `a` from its `JavaVM`.
// if `attach` attached it any Local references of thread are deleted.
pub fn (a &Attachment) detach() {
	if a.is_attached_here {
		FnI_(fn_at(a.vm, 5))(a.vm)
		a.is_attached_here = false
	}
}

pub struct JVM {
	lib &void
	vm  &JavaVM
	env &Env // `Env` of the thread that called `create_vm`
}

// find_libjvm returns path of `libjvm` of a JDK in `JAVA_HOME`.
// find_libjvm try various methods to locate it so do not call it in a hot loop.
pub fn find_libjvm(a mem.Allocator) !string {
	home := os.getenv('JAVA_HOME', context.temp_allocator) or { '' }
	if home == '' {
		exe := os.find_abs_path_of_executable('javac', context.temp_allocator) or {
			os.find_abs_path_of_executable('java', context.temp_allocator) or {
				return error('jni: no JDK found, set `JAVA_HOME`')
			}
		}

		// `<home>/bin/javac`
		real := os.real_path(exe, context.temp_allocator)
		home = os.dir(os.dir(real, context.temp_allocator), context.temp_allocator)
	}
	name := $if @os.windows {
		'jvm.dll'
	} $else $if @os.macos {
		'libjvm.dylib'
	} $else {
		'libjvm.so'
	}
	dir := $if @os.windows { 'bin' } $else { 'lib' }
	path := os.join_path(home, dir, 'server', name, context.temp_allocator)
	if os.is_file(path, context.temp_allocator) {
		return path.clone(a)
	}
	return error('jni: `${path}` not found'@error)
}

// create_vm starts a Java VM in process with `options` (`-Djava.class.path=...`, `-Xcheck:jni`) and returns it.
// NOTE: one process can only start one Java VM
pub fn create_vm(libjvm_path string, options []string) !JVM {
	lib := dl.open(libjvm_path, dl.c_rtld_now)
	if lib == nil {
		return error('jni: can not load `${libjvm_path}`: ${dl.dlerror(context.error_allocator)}'@error)
	}
	create := dl.sym(lib, 'JNI_CreateJavaVM')
	if create == nil {
		return error('jni: no `JNI_CreateJavaVM` in `${libjvm_path}`'@error)
	}
	// `JavaVMOption` is `{char* optionString; void* extraInfo}`
	option_slots := []u64{len: options.len * 2 + 2, init: 0, @allocator: context.temp_allocator}
	for i, option in options {
		p := &&void(&option_slots[i * 2])
		*p = &void(c_string(option, context.temp_allocator))
	}
	// `JavaVMInitArgs` is `{jint version; jint nOptions; JavaVMOption* options; jboolean ignoreUnrecognized}`
	init_args := [3]u64{}
	init_args[0] = u64(u32(c_version_1_8)) | (u64(u32(options.len)) << 32)
	options_ptr := &&void(&init_args[1])
	*options_ptr = &void(&option_slots[0])
	vm := &JavaVM(nil)
	env := &Env(nil)
	status := FnI_pp(create)(&void(&vm), &void(&env), &void(&init_args[0]))
	if status != c_ok {
		return error('jni: JNI_CreateJavaVM failed with ${status}'@error, code: c_error_jni)
	}
	return JVM{
		lib: lib
		vm:  vm
		env: env
	}
}

// destroy unloads Java VM `j`.
// NOTE: destroy should be called from the thread that started the same JVM!
pub fn (j &JVM) destroy() {
	FnI_(fn_at(j.vm, 3))(j.vm)
}
