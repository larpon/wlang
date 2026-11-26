// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import jni

// UIPost runs `job` with `data` on the Android UI thread and returns `false` if it can not.
pub alias UIPost = fn (job fn (data &void), data &void) bool

ui_post :UIPost= post_without_runtime

// post_without_runtime is a dummy `UIPost` callback.
fn post_without_runtime(job fn (data &void), data &void) bool {
	return false
}

// set_ui_post makes `run_on_ui_thread` post with `post`.
pub fn set_ui_post(post UIPost) {
	ui_post = post
}

// run_on_ui_thread runs `job` with `data` on the UI thread.
// NOTE: The UI thread must attach to the Java VM itself
pub fn run_on_ui_thread(job fn (data &void), data &void) ! {
	if !ui_post(job, data) {
		return error('jni.android: no UI thread runner, Android runtime should have sat it with `set_ui_post`?')
	}
}

@[jni_class: 'android/content/Context']
pub struct Context {
	ref &void
}

@[jni_class: 'java/lang/ClassLoader']
pub struct ClassLoader {
	ref &void
}

@[jni_class: 'android/widget/Toast']
pub struct Toast {
	ref &void
}

@[jni_class: 'java/lang/CharSequence']
pub struct CharSequence {
	ref &void
}

context_class := jni.system_class('android/content/Context')
get_class_loader := jni.method.<ClassLoader>(&context_class, 'getClassLoader')

// use_app_class_loader makes `jni` load classes with the `ClassLoader` of `activity` (a `Context`) so bindings to app classes work on native threads.
pub fn use_app_class_loader(env &jni.Env, activity jni.Object) ! {
	frame := env.frame(4)!
	defer {
		frame.free()
	}
	loader := get_class_loader.call0(env, activity)!
	jni.set_class_loader(env, jni.object(loader))!
}

pub enum ToastDuration {
	short
	long
}

toast_class := jni.system_class('android/widget/Toast')
make_text := jni.static_method.<Toast>(&toast_class, 'makeText')
show := jni.method.<jni.Void>(&toast_class, 'show')

// toast shows `text` in a toast of `ctx` (a `Context`).
// NOTE: toast should be called on the UI thread via `run_on_ui_thread`
pub fn toast(env &jni.Env, ctx jni.Object, text string, duration ToastDuration) ! {
	frame := env.frame(4)!
	defer {
		frame.free()
	}
	msg := env.string(text)!
	shown := make_text.call3(env, jni.cast.<Context>(ctx), jni.cast.<CharSequence>(msg), i32(duration))!
	show.call0(env, shown)!
}

@[jni_class: 'android/view/Window']
struct Window {
	ref &void
}

@[jni_class: 'android/view/View']
struct View {
	ref &void
}

@[jni_class: 'android/os/IBinder']
struct IBinder {
	ref &void
}

@[jni_class: 'android/view/inputmethod/InputMethodManager']
struct InputMethodManager {
	ref &void
}

@[jni_class: 'android/graphics/Rect']
struct Rect {
	ref &void
}

activity_class := jni.system_class('android/app/Activity')
get_window := jni.method.<Window>(&activity_class, 'getWindow')
get_system_service := jni.method.<jni.Object>(&activity_class, 'getSystemService')
input_method_service := jni.static_field.<jni.String>(&context_class, 'INPUT_METHOD_SERVICE')
window_class := jni.system_class('android/view/Window')
get_decor_view := jni.method.<View>(&window_class, 'getDecorView')
view_class := jni.system_class('android/view/View')
get_window_token := jni.method.<IBinder>(&view_class, 'getWindowToken')
get_height := jni.method.<i32>(&view_class, 'getHeight')
get_visible_frame := jni.method.<jni.Void>(&view_class, 'getWindowVisibleDisplayFrame')
imm_class := jni.system_class('android/view/inputmethod/InputMethodManager')
show_soft_input := jni.method.<bool>(&imm_class, 'showSoftInput')
hide_soft_input := jni.method.<bool>(&imm_class, 'hideSoftInputFromWindow')
rect_class := jni.system_class('android/graphics/Rect')
new_rect := jni.constructor.<Rect>(&rect_class)
rect_height := jni.method.<i32>(&rect_class, 'height')

// set_keyboard_visible shows or hides the soft keyboard of `activity` and returns `true` if it changed.
// NOTE: should be called on the UI thread
pub fn set_keyboard_visible(env &jni.Env, activity jni.Object, visible bool) !bool {
	frame := env.frame(8)!
	defer {
		frame.free()
	}
	service := input_method_service.get(env)!
	imm := jni.cast.<InputMethodManager>(get_system_service.call1(env, activity, service)!)
	decor_view := get_decor_view.call0(env, get_window.call0(env, activity)!)!
	if visible {
		return show_soft_input.call2(env, imm, decor_view, i32(0))
	}
	token := get_window_token.call0(env, decor_view)!
	return hide_soft_input.call2(env, imm, token, i32(0))
}

// is_keyboard_visible returns `true` if the soft keyboard *likely* covers part of `activity`.
// NOTE: should be called on the UI thread
pub fn is_keyboard_visible(env &jni.Env, activity jni.Object) !bool {
	frame := env.frame(8)!
	defer {
		frame.free()
	}
	decor_view := get_decor_view.call0(env, get_window.call0(env, activity)!)!
	visible_rect := new_rect.call0(env)!
	get_visible_frame.call1(env, decor_view, visible_rect)!
	view_height := get_height.call0(env, decor_view)!
	visible_height := rect_height.call0(env, visible_rect)!
	// keyboard covers more than a fifth of the view. system bars should be less, right??
	return f32(view_height - visible_height) > f32(view_height) * 0.2
}
