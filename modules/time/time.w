// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

libc :: $system_library 'libc'
$c libc {
	#include <time.h>
	$flag .ld -lc
}

// timespec is C `<time.h>` `struct timespec`.
@[typedef]
struct timespec {
	tv_sec  i64
	tv_nsec i64
}

fn c_clock_gettime(clk int, ts &timespec) int $foreign libc 'clock_gettime'

// c_clock_monotonic is the `CLOCK_MONOTONIC` id (`1` on Linux, `6` on macOS).
c_clock_monotonic :: $if @os.macos {
	6
} $else {
	1
}

// Duration is an elapsed time span in nanoseconds.
alias Duration = i64

nanosecond :: i64(1)
microsecond :: i64(1000)
millisecond :: i64(1000000)
second :: i64(1000000000)
minute :: i64(60000000000)
hour :: i64(3600000000000)

// nanoseconds returns the duration as an integer number of nanoseconds.
fn (d Duration) nanoseconds() i64 {
	return i64(d)
}

// microseconds returns the duration as an integer number of microseconds.
fn (d Duration) microseconds() i64 {
	return i64(d) / microsecond
}

// milliseconds returns the duration as an integer number of milliseconds.
fn (d Duration) milliseconds() i64 {
	return i64(d) / millisecond
}

// seconds returns the duration as a floating point number of seconds.
fn (d Duration) seconds() f64 {
	return f64(i64(d)) / f64(second)
}

// debug returns the duration in a compact human form (ns/us/ms/s).
fn (d Duration) debug(a mem.Allocator) string {
	n := i64(d)
	if n < microsecond {
		return '${n}ns'
	}
	if n < millisecond {
		return '${d.microseconds()}us'
	}
	if n < second {
		return '${d.milliseconds()}ms'
	}
	return '${d.seconds()}s'
}

// sys_mono_now returns a monotonically increasing time in nanoseconds.
fn sys_mono_now() u64 {
	ts := timespec{}
	c_clock_gettime(c_clock_monotonic, &ts)
	return u64(ts.tv_sec) * 1000000000 + u64(ts.tv_nsec)
}

// StopWatch measures elapsed time between `start` and `stop`/`elapsed`.
struct StopWatch {
	elapsed_ns u64
	start      u64
	end        u64
}

// new_stopwatch returns a `StopWatch` started at the current monotonic time.
fn new_stopwatch() StopWatch {
	return StopWatch{
		elapsed_ns: 0
		start:      sys_mono_now()
		end:        0
	}
}

// start (re)starts the stopwatch, keeping any accumulated `elapsed_ns`.
fn (sw &StopWatch) start() {
	sw.start = sys_mono_now()
	sw.end = 0
}

// restart restarts the stopwatch and clears accumulated time.
fn (sw &StopWatch) restart() {
	sw.start = sys_mono_now()
	sw.end = 0
	sw.elapsed_ns = 0
}

// stop marks the current monotonic time as the end point.
fn (sw &StopWatch) stop() {
	sw.end = sys_mono_now()
}

// elapsed returns the `Duration` since the last `start`.
fn (sw &StopWatch) elapsed() Duration {
	if sw.start > u64(0) {
		if sw.end == u64(0) {
			return Duration(i64(sys_mono_now() - sw.start + sw.elapsed_ns))
		}
		return Duration(i64(sw.end - sw.start + sw.elapsed_ns))
	}
	return Duration(i64(sw.elapsed_ns))
}
