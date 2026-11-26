// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Shows a toast through `jni.android` on the UI thread (`android.ui`) when the window appears and on each touch, and
// logs the soft keyboard state. Build and run with:
//   wlang -os android run -device auto examples/android/jni_toast
$import android
$import android.ui
$import gfx
$import jni
$import jni.android as jni_android
$import os.input

// post runs `job` on the UI thread for `jni.android.run_on_ui_thread`.
fn post(job fn (data &void), data &void) bool {
	ui.run(job, data) or {
		println('jni_toast: ui.run failed: ${err.msg()}'@(context.temp_allocator))
		return false
	}
	return true
}

// show_toast runs on the UI thread, which is attached to the JVM.
fn show_toast(data &void) {
	vm := &jni.JavaVM(android.vm())
	env := jni.env_for_thread(vm) or {
		println('jni_toast: no JNIEnv on the UI thread')
		return
	}
	activity := jni.Object{
		ref: android.activity().clazz
	}
	jni_android.toast(env, activity, 'Hello from W through JNI', .short) or {
		println('jni_toast: toast failed: ${err.msg()}'@(context.temp_allocator))
		return
	}
	visible := jni_android.is_keyboard_visible(env, activity) or {
		println('jni_toast: keyboard state failed: ${err.msg()}'@(context.temp_allocator))
		return
	}
	println('jni_toast: toast shown, soft keyboard visible: ${visible}'@(context.temp_allocator))
}

fn main() {
	jni_android.set_ui_post(post)
	ctx := gfx.new() or { panic(err.msg()) }
	window := ctx.make_window(sample_count: 1) or {
		println('jni_toast: no window: ${err.msg()}')
		ctx.free()
		return
	}
	is_first_frame := true
	event := input.Event{}
	for !ctx.window_should_close(window) {
		for ctx.poll_event(&event) {
			if event.type == .touch_down || event.type == .mouse_down {
				jni_android.run_on_ui_thread(show_toast, nil) or { println('jni_toast: ${err.msg()}') }
			}
		}
		if is_first_frame {
			is_first_frame = false
			ui.run(show_toast, nil) or { println('jni_toast: ${err.msg()}') }
		}
		target := ctx.window_image(window) or { break }
		ctx.begin_pass(target: target, clear_color: gfx.rgb(20, 90, 60)) or { panic(err.msg()) }
		ctx.end_pass()
		ctx.commit()
		ctx.present(window) or { println('jni_toast: ${err.msg()}') }
	}
	ctx.close_window(window)
	ctx.free()
}
