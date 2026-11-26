// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os

libandroid :: $system_library 'libandroid'
$c libandroid {
	#include "@code.dir/android.h"
	$flag .ld -landroid
	$flag .ld -llog
}

// NOTE: 32-bit layouts have no `@[size]`, the host pass of a cross build checks it with 64-bit pointers
$if @arch.arm32 || @arch.i386 {
	@[foreign: libandroid; typedef]
	struct ANativeActivityCallbacks {
		onStart                    &void
		onResume                   &void
		onSaveInstanceState        &void
		onPause                    &void
		onStop                     &void
		onDestroy                  &void
		onWindowFocusChanged       &void
		onNativeWindowCreated      &void
		onNativeWindowResized      &void
		onNativeWindowRedrawNeeded &void
		onNativeWindowDestroyed    &void
		onInputQueueCreated        &void
		onInputQueueDestroyed      &void
		onContentRectChanged       &void
		onConfigurationChanged     &void
		onLowMemory                &void
	}

	@[foreign: libandroid; typedef]
	struct ANativeActivity {
		callbacks        &ANativeActivityCallbacks
		vm               &void
		env              &void
		clazz            &void
		internalDataPath &char
		externalDataPath &char
		sdkVersion       i32
		instance         &void
		assetManager     &void
		obbPath          &char
	}

	@[foreign: libandroid; typedef]
	struct JNINativeMethod {
		name      &char
		signature &char
		fnPtr     &void
	}
} $else {
	@[foreign: libandroid; typedef; size: 128]
	struct ANativeActivityCallbacks {
		onStart                    &void
		onResume                   &void
		onSaveInstanceState        &void
		onPause                    &void
		onStop                     &void
		onDestroy                  &void
		onWindowFocusChanged       &void
		onNativeWindowCreated      &void
		onNativeWindowResized      &void
		onNativeWindowRedrawNeeded &void
		onNativeWindowDestroyed    &void
		onInputQueueCreated        &void
		onInputQueueDestroyed      &void
		onContentRectChanged       &void
		onConfigurationChanged     &void
		onLowMemory                &void
	}

	@[foreign: libandroid; typedef; size: 80]
	struct ANativeActivity {
		callbacks        &ANativeActivityCallbacks
		vm               &void
		env              &void
		clazz            &void
		internalDataPath &char
		externalDataPath &char
		sdkVersion       i32
		instance         &void
		assetManager     &void
		obbPath          &char
	}

	@[foreign: libandroid; typedef; size: 24]
	struct JNINativeMethod {
		name      &char
		signature &char
		fnPtr     &void
	}
}

@[foreign: libandroid; typedef; size: 16]
struct ARect {
	left   i32
	top    i32
	right  i32
	bottom i32
}

// NativeActivity is the `ANativeActivity` of the app. `clazz` is the `WActivity` object (a JNI global reference),
// `vm` the `JavaVM`, `env` the `JNIEnv` of the UI thread.
pub alias NativeActivity = ANativeActivity

fn callback_on_start() &void $foreign libandroid 'w_android_callback_on_start'
fn callback_on_resume() &void $foreign libandroid 'w_android_callback_on_resume'
fn callback_on_save_instance_state() &void $foreign libandroid 'w_android_callback_on_save_instance_state'
fn callback_on_pause() &void $foreign libandroid 'w_android_callback_on_pause'
fn callback_on_stop() &void $foreign libandroid 'w_android_callback_on_stop'
fn callback_on_destroy() &void $foreign libandroid 'w_android_callback_on_destroy'
fn callback_on_window_focus_changed() &void $foreign libandroid 'w_android_callback_on_window_focus_changed'
fn callback_on_native_window_created() &void $foreign libandroid 'w_android_callback_on_native_window_created'
fn callback_on_native_window_resized() &void $foreign libandroid 'w_android_callback_on_native_window_resized'
fn callback_on_native_window_redraw_needed() &void $foreign libandroid 'w_android_callback_on_native_window_redraw_needed'
fn callback_on_native_window_destroyed() &void $foreign libandroid 'w_android_callback_on_native_window_destroyed'
fn callback_on_input_queue_created() &void $foreign libandroid 'w_android_callback_on_input_queue_created'
fn callback_on_input_queue_destroyed() &void $foreign libandroid 'w_android_callback_on_input_queue_destroyed'
fn callback_on_content_rect_changed() &void $foreign libandroid 'w_android_callback_on_content_rect_changed'
fn callback_on_configuration_changed() &void $foreign libandroid 'w_android_callback_on_configuration_changed'
fn callback_on_low_memory() &void $foreign libandroid 'w_android_callback_on_low_memory'
fn main_thread_start() &void $foreign libandroid 'w_android_main_thread_start'

fn w_main(argc int, argv &&char) int $foreign libandroid '__w_main'

fn pthread_mutex_init(mutex &void, attr &void) int $foreign libandroid
fn pthread_mutex_lock(mutex &void) int $foreign libandroid
fn pthread_mutex_unlock(mutex &void) int $foreign libandroid
fn pthread_cond_init(cond &void, attr &void) int $foreign libandroid
fn pthread_cond_wait(cond &void, mutex &void) int $foreign libandroid
fn pthread_cond_broadcast(cond &void) int $foreign libandroid
fn pthread_create(thread &u64, attr &void, start &void, arg &void) int $foreign libandroid
fn pthread_detach(thread u64) int $foreign libandroid
fn malloc(size usize) &void $foreign libandroid
fn strlen(text &char) usize $foreign libandroid

fn ALooper_prepare(options int) &void $foreign libandroid
fn ALooper_pollOnce(timeout_ms int, out_fd &int, out_events &int, out_data &&void) int $foreign libandroid
fn ALooper_wake(looper &void) $foreign libandroid
fn AInputQueue_attachLooper(queue &void, looper &void, ident int, callback &void, data &void) $foreign libandroid
fn AInputQueue_detachLooper(queue &void) $foreign libandroid
fn AInputQueue_getEvent(queue &void, out_event &&void) i32 $foreign libandroid
fn AInputQueue_preDispatchEvent(queue &void, event &void) i32 $foreign libandroid
fn AInputQueue_finishEvent(queue &void, event &void, handled int) $foreign libandroid
fn ANativeActivity_finish(activity &ANativeActivity) $foreign libandroid

fn jni_call_ippp(f &void, a &void, b &void, c &void) i32 $foreign libandroid 'w_android_jni_ippp'
fn jni_call_ip(f &void, a &void) i32 $foreign libandroid 'w_android_jni_ip'
fn jni_call_ipppi(f &void, a &void, b &void, c &void, d i32) i32 $foreign libandroid 'w_android_jni_ipppi'
fn jni_call_ppp(f &void, a &void, b &void) &void $foreign libandroid 'w_android_jni_ppp'
fn jni_call_ppppp(f &void, a &void, b &void, c &void, d &void) &void $foreign libandroid 'w_android_jni_ppppp'
fn jni_call_vpppp(f &void, a &void, b &void, c &void, d &void) $foreign libandroid 'w_android_jni_vpppp'
fn jni_call_vpp(f &void, a &void, b &void) $foreign libandroid 'w_android_jni_vpp'
fn jni_call_vp(f &void, a &void) $foreign libandroid 'w_android_jni_vp'
fn jni_call_up(f &void, a &void) u8 $foreign libandroid 'w_android_jni_up'

// `JNIInvokeInterface` (`JavaVM`) fn table indices
c_jvm_attach_current_thread :: 4 // jint AttachCurrentThread(JavaVM*, JNIEnv**, void* args)
c_jvm_detach_current_thread :: 5 // jint DetachCurrentThread(JavaVM*)
c_jvm_get_env :: 6 // jint GetEnv(JavaVM*, void** env, jint version)

// `JNINativeInterface` (`JNIEnv`) fn table indices
c_jni_exception_describe :: 16 // void ExceptionDescribe(JNIEnv*)
c_jni_exception_clear :: 17 // void ExceptionClear(JNIEnv*)
c_jni_delete_local_ref :: 23 // void DeleteLocalRef(JNIEnv*, jobject)
c_jni_get_object_class :: 31 // jclass GetObjectClass(JNIEnv*, jobject)
c_jni_get_method_id :: 33 // jmethodID GetMethodID(JNIEnv*, jclass, const char* name, const char* sig)
c_jni_call_void_method_a :: 63 // void CallVoidMethodA(JNIEnv*, jobject, jmethodID, const jvalue*)
c_jni_register_natives :: 215 // jint RegisterNatives(JNIEnv*, jclass, const JNINativeMethod*, jint)
c_jni_exception_check :: 228 // jboolean ExceptionCheck(JNIEnv*)

c_jni_version_1_6 :: 0x00010006 // JNI_VERSION_1_6
c_looper_prepare_allow_non_callbacks :: 1 // ALOOPER_PREPARE_ALLOW_NON_CALLBACKS
c_looper_id_input :: 1 // looper ident of attached input queue
c_event_queue_max :: 64 // max pending `Event`s, the oldest are dropped if full
c_c_string_max :: 256 // max byte length of a name passed to JNI

// App is the state shared between the UI thread callbacks and the W main thread. `mutex` guards all fields
// written by both threads.
struct App {
	activity              &ANativeActivity
	mutex                 [8]u64 // pthread_mutex_t
	cond                  [8]u64 // pthread_cond_t
	looper                &void
	main_env              &void
	events                [c_event_queue_max]Event
	event_head            int
	event_count           int
	window                &void
	input_queue           &void
	window_destroy_count  int
	window_release_count  int
	queue_destroy_count   int
	queue_release_count   int
	save_request_count    int
	save_reply_count      int
	saved_state           &u8
	saved_state_size      usize
	is_window_release_due bool
	is_save_reply_due     bool
	is_destroy_requested  bool
	is_main_done          bool
	is_resumed            bool
	is_focused            bool
}

app := App{}

// on_create starts the W main thread, Called by `NativeActivity` on the UI thread.
@[export: 'ANativeActivity_onCreate']
fn on_create(activity &ANativeActivity, saved_state &void, saved_state_size usize) {
	// NOTE: a process can create the activity again after `main` returned
	app = App{}
	app.activity = activity
	os.set_app_data_dir(c_string_view(activity.internalDataPath))
	pthread_mutex_init(&app.mutex[0], nil)
	pthread_cond_init(&app.cond[0], nil)
	if saved_state != nil && saved_state_size > usize(0) {
		app.saved_state = &u8(malloc(saved_state_size))
		mem.memcpy(app.saved_state, saved_state, isize(saved_state_size))
		app.saved_state_size = saved_state_size
	}
	callbacks := activity.callbacks
	callbacks.onStart = callback_on_start()
	callbacks.onResume = callback_on_resume()
	callbacks.onSaveInstanceState = callback_on_save_instance_state()
	callbacks.onPause = callback_on_pause()
	callbacks.onStop = callback_on_stop()
	callbacks.onDestroy = callback_on_destroy()
	callbacks.onWindowFocusChanged = callback_on_window_focus_changed()
	callbacks.onNativeWindowCreated = callback_on_native_window_created()
	callbacks.onNativeWindowResized = callback_on_native_window_resized()
	callbacks.onNativeWindowRedrawNeeded = callback_on_native_window_redraw_needed()
	callbacks.onNativeWindowDestroyed = callback_on_native_window_destroyed()
	callbacks.onInputQueueCreated = callback_on_input_queue_created()
	callbacks.onInputQueueDestroyed = callback_on_input_queue_destroyed()
	callbacks.onContentRectChanged = callback_on_content_rect_changed()
	callbacks.onConfigurationChanged = callback_on_configuration_changed()
	callbacks.onLowMemory = callback_on_low_memory()
	main_thread_id := u64(0)
	if pthread_create(&main_thread_id, nil, main_thread_start(), nil) != 0 {
		println('android: starting W main thread failed')
		ANativeActivity_finish(activity)
		return
	}
	pthread_detach(main_thread_id)
}

// main_thread runs `main` of the program in a thread attached to the JVM with an `ALooper`.
@[export: 'w_android_main_thread']
fn main_thread(arg &void) &void {
	looper :: ALooper_prepare(c_looper_prepare_allow_non_callbacks)
	env := &void(0)
	java_vm :: app.activity.vm
	if jni_call_ippp(jni_fn(java_vm, c_jvm_attach_current_thread), java_vm, &env, nil) != 0 {
		println('android: AttachCurrentThread failed')
		env = nil
	}
	pthread_mutex_lock(&app.mutex[0])
	app.looper = looper
	app.main_env = env
	pthread_mutex_unlock(&app.mutex[0])
	program_name := 'w'
	argv := [2]&char{&char(program_name.str), nil}
	w_main(1, &argv[0])
	if app.input_queue != nil {
		AInputQueue_detachLooper(app.input_queue)
	}
	pthread_mutex_lock(&app.mutex[0])
	app.is_main_done = true
	app.input_queue = nil
	app.window = nil
	is_finish_needed :: !app.is_destroy_requested
	pthread_cond_broadcast(&app.cond[0])
	pthread_mutex_unlock(&app.mutex[0])
	if is_finish_needed {
		ANativeActivity_finish(app.activity)
	}
	if env != nil {
		jni_call_ip(jni_fn(java_vm, c_jvm_detach_current_thread), java_vm)
	}
	return nil
}

// jni_fn returns entry `index` of fn table of JNI interface pointer `interface` (a `JNIEnv*` or `JavaVM*`).
fn jni_fn(interface &void, index int) &void {
	table :: *&&&void(interface)
	return *(table + index * int($sizeof(&void)))
}

// push_event_locked queues `event` for the main thread and wakes its looper. The caller locks `app.mutex`.
fn push_event_locked(event Event) {
	if app.is_main_done {
		return
	}
	if app.event_count == c_event_queue_max {
		app.event_head = (app.event_head + 1) % c_event_queue_max
		app.event_count--
	}
	app.events[(app.event_head + app.event_count) % c_event_queue_max] = event
	app.event_count++
	if app.looper != nil {
		ALooper_wake(app.looper)
	}
}

fn push_event(event Event) {
	pthread_mutex_lock(&app.mutex[0])
	push_event_locked(event)
	pthread_mutex_unlock(&app.mutex[0])
}

fn push_kind(kind EventKind) {
	push_event(Event{
		kind: kind
	})
}

@[export: 'w_android_on_start']
fn on_start(activity &void) {
	push_kind(.start)
}

@[export: 'w_android_on_resume']
fn on_resume(activity &void) {
	push_kind(.resume)
}

@[export: 'w_android_on_pause']
fn on_pause(activity &void) {
	push_kind(.pause)
}

@[export: 'w_android_on_stop']
fn on_stop(activity &void) {
	push_kind(.stop)
}

@[export: 'w_android_on_low_memory']
fn on_low_memory(activity &void) {
	push_kind(.low_memory)
}

@[export: 'w_android_on_configuration_changed']
fn on_configuration_changed(activity &void) {
	push_kind(.config_changed)
}

@[export: 'w_android_on_window_focus_changed']
fn on_window_focus_changed(activity &void, has_focus i32) {
	push_kind(if has_focus != 0 { .focus_gained } else { .focus_lost })
}

@[export: 'w_android_on_content_rect_changed']
fn on_content_rect_changed(activity &void, rect &ARect) {
	push_event(Event{
		kind:   .content_rect_changed
		x:      rect.left
		y:      rect.top
		width:  rect.right - rect.left
		height: rect.bottom - rect.top
	})
}

@[export: 'w_android_on_native_window_created']
fn on_native_window_created(activity &void, window &void) {
	push_event(Event{
		kind:   .window_created
		window: window
	})
}

@[export: 'w_android_on_native_window_resized']
fn on_native_window_resized(activity &void, window &void) {
	push_event(Event{
		kind:   .window_resized
		window: window
	})
}

@[export: 'w_android_on_native_window_redraw_needed']
fn on_native_window_redraw_needed(activity &void, window &void) {
	push_event(Event{
		kind:   .window_redraw_needed
		window: window
	})
}

// on_native_window_destroyed returns after the main thread released `window`, the system frees it after the return.
@[export: 'w_android_on_native_window_destroyed']
fn on_native_window_destroyed(activity &void, window &void) {
	pthread_mutex_lock(&app.mutex[0])
	push_event_locked(Event{
		kind:   .window_destroyed
		window: window
	})
	app.window_destroy_count++
	for !app.is_main_done && app.window_release_count < app.window_destroy_count {
		pthread_cond_wait(&app.cond[0], &app.mutex[0])
	}
	pthread_mutex_unlock(&app.mutex[0])
}

@[export: 'w_android_on_input_queue_created']
fn on_input_queue_created(activity &void, queue &void) {
	push_event(Event{
		kind:        .input_queue_created
		input_queue: queue
	})
}

// on_input_queue_destroyed returns after the main thread detached `queue` from its looper.
@[export: 'w_android_on_input_queue_destroyed']
fn on_input_queue_destroyed(activity &void, queue &void) {
	pthread_mutex_lock(&app.mutex[0])
	push_event_locked(Event{
		kind:        .input_queue_destroyed
		input_queue: queue
	})
	app.queue_destroy_count++
	for !app.is_main_done && app.queue_release_count < app.queue_destroy_count {
		pthread_cond_wait(&app.cond[0], &app.mutex[0])
	}
	pthread_mutex_unlock(&app.mutex[0])
}

// on_save_instance_state returns the state the main thread gave `set_saved_state`, a `malloc` copy the system frees.
@[export: 'w_android_on_save_instance_state']
fn on_save_instance_state(activity &void, out_size &usize) &void {
	pthread_mutex_lock(&app.mutex[0])
	push_event_locked(Event{
		kind: .save_state
	})
	app.save_request_count++
	for !app.is_main_done && app.save_reply_count < app.save_request_count {
		pthread_cond_wait(&app.cond[0], &app.mutex[0])
	}
	state := &void(0)
	*out_size = usize(0)
	if app.saved_state != nil && app.saved_state_size > usize(0) {
		state = malloc(app.saved_state_size)
		mem.memcpy(state, app.saved_state, isize(app.saved_state_size))
		*out_size = app.saved_state_size
	}
	pthread_mutex_unlock(&app.mutex[0])
	return state
}

// on_destroy returns after `main` returned.
@[export: 'w_android_on_destroy']
fn on_destroy(activity &void) {
	pthread_mutex_lock(&app.mutex[0])
	app.is_destroy_requested = true
	push_event_locked(Event{
		kind: .destroy
	})
	for !app.is_main_done {
		pthread_cond_wait(&app.cond[0], &app.mutex[0])
	}
	pthread_mutex_unlock(&app.mutex[0])
}

// finish_pending_replies releases the window and answers a save request the last `poll_event` returned.
// The caller locks `app.mutex`.
fn finish_pending_replies_locked() {
	if app.is_window_release_due {
		app.is_window_release_due = false
		app.window = nil
		app.window_release_count++
		pthread_cond_broadcast(&app.cond[0])
	}
	if app.is_save_reply_due {
		app.is_save_reply_due = false
		app.save_reply_count++
		pthread_cond_broadcast(&app.cond[0])
	}
}

// poll_event pops the next pending activity event into `event`, or returns `false` if none is pending.
// A `window_destroyed` window is released at the next `poll_event` or `wait_event`, or with `release_window`.
// NOTE: call it on the W main thread only (the thread running `main`)
pub fn poll_event(event &Event) bool {
	pthread_mutex_lock(&app.mutex[0])
	finish_pending_replies_locked()
	if app.event_count == 0 {
		pthread_mutex_unlock(&app.mutex[0])
		return false
	}
	next :: app.events[app.event_head]
	app.event_head = (app.event_head + 1) % c_event_queue_max
	app.event_count--
	match next.kind {
		.window_created {
			app.window = next.window
		}
		.window_destroyed {
			app.is_window_release_due = true
		}
		.input_queue_created {
			if app.input_queue != nil {
				AInputQueue_detachLooper(app.input_queue)
			}
			app.input_queue = next.input_queue
			AInputQueue_attachLooper(app.input_queue, app.looper, c_looper_id_input, nil, nil)
		}
		.input_queue_destroyed {
			if app.input_queue == next.input_queue {
				AInputQueue_detachLooper(app.input_queue)
				app.input_queue = nil
			}
			app.queue_release_count++
			pthread_cond_broadcast(&app.cond[0])
		}
		.save_state {
			app.is_save_reply_due = true
		}
		.resume {
			app.is_resumed = true
		}
		.pause {
			app.is_resumed = false
		}
		.focus_gained {
			app.is_focused = true
		}
		.focus_lost {
			app.is_focused = false
		}
		else {}
	}
	pthread_mutex_unlock(&app.mutex[0])
	*event = next
	return true
}

// wait_event waits up to `timeout_ms` milliseconds (`-1` is forever) for an activity event and pops it into
// `event`. Returns `false` on timeout, on pending input of `next_input_event` or on `ALooper_wake`.
// Pending input returns at once until it is read with `next_input_event`.
// NOTE: call it on the W main thread only
pub fn wait_event(event &Event, timeout_ms int) bool {
	if poll_event(event) {
		return true
	}
	ALooper_pollOnce(timeout_ms, nil, nil, nil)
	return poll_event(event)
}

// release_window releases the window of the last `window_destroyed` event before next `poll_event` does.
// Free all surfaces of the window first.
pub fn release_window() {
	pthread_mutex_lock(&app.mutex[0])
	if app.is_window_release_due {
		app.is_window_release_due = false
		app.window = nil
		app.window_release_count++
		pthread_cond_broadcast(&app.cond[0])
	}
	pthread_mutex_unlock(&app.mutex[0])
}

// set_saved_state copies `data` as state a recreated activity gets from `saved_state`. Call it after a
// `save_state` event and before the next `poll_event`.
pub fn set_saved_state(data []u8) {
	pthread_mutex_lock(&app.mutex[0])
	app.saved_state = &u8(malloc(usize(data.len)))
	mem.memcpy(app.saved_state, data.data, isize(data.len))
	app.saved_state_size = usize(data.len)
	pthread_mutex_unlock(&app.mutex[0])
}

// saved_state returns a copy of state saved by `set_saved_state` of a previous instance of the activity, or an
// empty array.
pub fn saved_state(a mem.Allocator) []u8 {
	bytes := []u8{len: int(app.saved_state_size), @allocator: a}
	if bytes.len > 0 {
		mem.memcpy(bytes.data, app.saved_state, isize(bytes.len))
	}
	return bytes
}

// window returns the `ANativeWindow` of the last `window_created` event, or `nil` if there is none.
pub fn window() &void {
	return app.window
}

// input_queue returns the `AInputQueue` attached to the main thread looper, or `nil` if there is none.
pub fn input_queue() &void {
	return app.input_queue
}

// next_input_event returns the next `AInputEvent` of the input queue not taken by the input method, or `nil`.
// Pass the event to `finish_input_event` once handled.
pub fn next_input_event() &void {
	queue :: app.input_queue
	if queue == nil {
		return nil
	}
	for {
		event := &void(0)
		if AInputQueue_getEvent(queue, &event) < 0 {
			return nil
		}
		// the input method may consume the event, it then finishes it
		if AInputQueue_preDispatchEvent(queue, event) != 0 {
			continue
		}
		return event
	}
	return nil
}

// finish_input_event ends handling of `event` of `next_input_event`. Unhandled events get default handling,
// like the back key finishing the activity.
pub fn finish_input_event(event &void, is_handled bool) {
	if app.input_queue != nil {
		AInputQueue_finishEvent(app.input_queue, event, if is_handled { 1 } else { 0 })
	}
}

// activity returns the `NativeActivity` of the app.
pub fn activity() &NativeActivity {
	return app.activity
}

// asset_manager returns the `AAssetManager` of the APK assets.
pub fn asset_manager() &void {
	return app.activity.assetManager
}

// vm returns the `JavaVM` of the app.
pub fn vm() &void {
	return app.activity.vm
}

// main_env returns the `JNIEnv` of the W main thread, or `nil` if attaching it to the JVM failed.
pub fn main_env() &void {
	return app.main_env
}

// sdk_version returns the API level of the device.
pub fn sdk_version() int {
	return int(app.activity.sdkVersion)
}

// internal_data_path returns the private app data dir.
// NOTE: do not free the returned string
pub fn internal_data_path() string {
	return c_string_view(app.activity.internalDataPath)
}

// external_data_path returns the app data dir on external storage, or an empty string.
// NOTE: do not free the returned string
pub fn external_data_path() string {
	return c_string_view(app.activity.externalDataPath)
}

fn c_string_view(text &char) string {
	if text == nil {
		return ''
	}
	return string{
		str: &u8(text)
		len: u32(strlen(text))
	}
}

// is_destroy_requested returns `true` after the activity is destroyed, `main` should return.
pub fn is_destroy_requested() bool {
	return app.is_destroy_requested
}

// is_resumed returns `true` between the `resume` and `pause` events.
pub fn is_resumed() bool {
	return app.is_resumed
}

// is_focused returns `true` if the activity window has input focus.
pub fn is_focused() bool {
	return app.is_focused
}

// finish asks the system to close the activity.
pub fn finish() {
	ANativeActivity_finish(app.activity)
}

// thread_env returns the `JNIEnv` of the calling thread.
fn thread_env() !&void {
	env := &void(0)
	java_vm :: app.activity.vm
	if jni_call_ippp(jni_fn(java_vm, c_jvm_get_env), java_vm, &env, &void(usize(c_jni_version_1_6))) != 0 || env == nil {
		return error('android: the calling thread is not attached to the JVM')
	}
	return env
}

// check_java_exception checks for a pending Java exception of `env`. It logs and clears it.
fn check_java_exception(env &void, what string) ! {
	if jni_call_up(jni_fn(env, c_jni_exception_check), env) != u8(0) {
		jni_call_vp(jni_fn(env, c_jni_exception_describe), env)
		jni_call_vp(jni_fn(env, c_jni_exception_clear), env)
		return error('android: ${what} threw a Java exception'@error)
	}
}

// c_string_copy copies `text` with a terminating 0 to `buf`.
fn c_string_copy(text string, buf &[c_c_string_max]u8) ! {
	if int(text.len) >= c_c_string_max {
		return error('android: `${text}` is longer than ${c_c_string_max - 1} bytes'@error)
	}
	mem.memcpy(&buf[0], text.str, isize(text.len))
	buf[int(text.len)] = u8(0)
}

// call_activity_method calls void Java method `name` with JNI `signature` on the activity object,
// with `args` the `jvalue`s of the parameters (`nil` if there are none). Call it on a thread attached to the JVM.
pub fn call_activity_method(name string, signature string, args &i64) ! {
	env :: thread_env()!
	name_buf := [c_c_string_max]u8{}
	signature_buf := [c_c_string_max]u8{}
	c_string_copy(name, &name_buf)!
	c_string_copy(signature, &signature_buf)!
	object :: app.activity.clazz
	class :: jni_call_ppp(jni_fn(env, c_jni_get_object_class), env, object)
	method :: jni_call_ppppp(jni_fn(env, c_jni_get_method_id), env, class, &name_buf[0], &signature_buf[0])
	jni_call_vpp(jni_fn(env, c_jni_delete_local_ref), env, class)
	if method == nil {
		check_java_exception(env, 'GetMethodID') or {}
		return error('android: the activity has no method `${name}` `${signature}`'@error)
	}
	jni_call_vpppp(jni_fn(env, c_jni_call_void_method_a), env, object, method, args)
	check_java_exception(env, name)!
}

// register_activity_native sets C fn `fn_ptr` as implementation of native Java method `name` with JNI `signature`
// of the activity class. Call it on a thread attached to the JVM.
pub fn register_activity_native(name string, signature string, fn_ptr &void) ! {
	env :: thread_env()!
	name_buf := [c_c_string_max]u8{}
	signature_buf := [c_c_string_max]u8{}
	c_string_copy(name, &name_buf)!
	c_string_copy(signature, &signature_buf)!
	method := JNINativeMethod{
		name:      &char(&name_buf[0])
		signature: &char(&signature_buf[0])
		fnPtr:     fn_ptr
	}
	class :: jni_call_ppp(jni_fn(env, c_jni_get_object_class), env, app.activity.clazz)
	result :: jni_call_ipppi(jni_fn(env, c_jni_register_natives), env, class, &method, 1)
	jni_call_vpp(jni_fn(env, c_jni_delete_local_ref), env, class)
	if result != 0 {
		check_java_exception(env, 'RegisterNatives') or {}
		return error('android: registering native `${name}` `${signature}` failed'@error)
	}
}

// show_keyboard shows the soft keyboard through `WActivity.showSoftKeyboard`.
pub fn show_keyboard() ! {
	call_activity_method('showSoftKeyboard', '()V', nil)!
}

// set_fullscreen hides the status and navigation bars if `is_fullscreen` (immersive mode), or shows them, through
// `WActivity.setFullscreen`.
pub fn set_fullscreen(is_fullscreen bool) ! {
	// one `jboolean` `jvalue`
	args := [1]i64{}
	args[0] = if is_fullscreen { 1 } else { 0 }
	call_activity_method('setFullscreen', '(Z)V', &args[0])!
}

// hide_keyboard hides the soft keyboard through `WActivity.hideSoftKeyboard`.
pub fn hide_keyboard() ! {
	call_activity_method('hideSoftKeyboard', '()V', nil)!
}
