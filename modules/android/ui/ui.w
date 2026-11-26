// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import android

libandroid_ui :: $system_library 'libandroid'
$c libandroid_ui {
	#include <stdlib.h>
	#define w_android_ui_native() ((void*)w_android_on_ui_run)
}

fn ui_native() &void $foreign libandroid_ui 'w_android_ui_native'
fn malloc(size usize) &void $foreign libandroid_ui
fn free(ptr &void) $foreign libandroid_ui

// UIFn is a fn `run` calls on the UI thread.
pub alias UIFn = fn (data &void)

struct UICall {
	ui_fn UIFn
}

is_native_registered := false

// run runs `ui_fn` with `data` on the UI thread through `WActivity.uiRun`. It returns before `ui_fn` runs.
// Call it on a thread attached to the JVM, for example, the W main thread.
pub fn run(ui_fn UIFn, data &void) ! {
	if !is_native_registered {
		android.register_activity_native('onUIRun', '(JJ)V', ui_native())!
		is_native_registered = true
	}
	call := &UICall(malloc(usize($sizeof(UICall))))
	call.ui_fn = ui_fn
	args := [2]i64{i64(usize(call)), i64(usize(data))}
	android.call_activity_method('uiRun', '(JJ)V', &args[0]) or {
		free(call)
		return err
	}
}

// on_ui_run implements native Java method `WActivity.onUIRun(long call, long data)`.
@[export: 'w_android_on_ui_run']
fn on_ui_run(env &void, activity &void, call_address i64, data i64) {
	call :: &UICall(usize(call_address))
	ui_fn :: call.ui_fn
	free(call)
	ui_fn(&void(usize(data)))
}
