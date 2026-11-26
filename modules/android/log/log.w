// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Priority is the logcat priority of a message, with `android_LogPriority` values.
pub enum Priority {
	verbose = 2
	debug   = 3
	info    = 4
	warn    = 5
	error   = 6
}

// letter returns the one letter logcat name of `p`, like `I` for `info`.
pub fn (p Priority) letter() string {
	return match p {
		.verbose { 'V' }
		.debug { 'D' }
		.info { 'I' }
		.warn { 'W' }
		.error { 'E' }
	}
}

$if @os.android {
	liblog :: $system_library 'liblog'
	$c liblog {
		#include <android/log.h>
		$flag .ld -llog
	}

	fn __android_log_write(priority int, tag &char, text &char) int $foreign liblog
}

// write writes `msg` with `tag` and `priority` to logcat on Android, to stderr on other platforms.
// NOTE: `tag` and `msg` MUST end with a 0 byte
pub fn write(priority Priority, tag string, msg string) {
	$if @os.android {
		__android_log_write(int(priority), &char(tag.str), &char(msg.str))
	} $else {
		eprintln('${priority.letter()} ${tag}: ${msg}'@(context.temp_allocator))
	}
}

// debug writes `msg` with `tag` at `debug` priority.
pub fn debug(tag string, msg string) {
	write(.debug, tag, msg)
}

// info writes `msg` with `tag` at `info` priority.
pub fn info(tag string, msg string) {
	write(.info, tag, msg)
}

// warn writes `msg` with `tag` at `warn` priority.
pub fn warn(tag string, msg string) {
	write(.warn, tag, msg)
}

// err writes `msg` with `tag` at `error` priority.
pub fn err(tag string, msg string) {
	write(.error, tag, msg)
}
