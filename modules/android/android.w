// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// EventKind is the kind of an activity `Event`.
pub enum EventKind {
	none
	start
	resume
	pause
	stop
	destroy // activity is destroyed, `main` should return ASAP
	focus_gained
	focus_lost
	window_created // `Event.window` can be drawn to from this point on
	window_resized
	window_redraw_needed
	window_destroyed // `Event.window` must be released, see `release_window`
	input_queue_created // input events are read with `next_input_event`
	input_queue_destroyed
	content_rect_changed // `Event.x`, `y`, `width` and `height` the area not covered by system UI
	config_changed
	low_memory
	save_state // `set_saved_state` before next `poll_event` saves state
}

pub struct Event {
	kind        EventKind
	window      &void // `ANativeWindow` of `window_*` events
	input_queue &void // `AInputQueue` of `input_queue_*` events
	x           int
	y           int
	width       int
	height      int
}

$if @os.android {
	$load './app_android.w'
} $else {
	$error('android: `android` module needs `-os android`, `android.log` and `android.config` work on all platforms')
}
