// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

$load './calendar.w'

libc :: $system_library 'libc'
$c libc {
	#include <time.h>
	$flag .ld -lc
}

// timespec is C `<time.h>` `struct timespec`.
@[typedef]
pub struct timespec {
	tv_sec  i64
	tv_nsec i64
}

fn c_clock_gettime(clk int, ts &timespec) int $foreign libc 'clock_gettime'

fn c_nanosleep(req &timespec, rem &timespec) int $foreign libc 'nanosleep'

// c_eintr is POSIX `EINTR`: a call was interrupted by a signal before it finished.
c_eintr :: 4

fn c_errno_location() &int $foreign libc '__errno_location'

fn c_errno_bsd() &int $foreign libc '__error'

// errno returns the calling thread's C `errno`.
fn errno() int {
	$if @os.macos || @os.freebsd || @os.openbsd {
		return c_errno_bsd()[0]
	}
	return c_errno_location()[0]
}

// c_clock_monotonic is the `CLOCK_MONOTONIC` id (`1` on Linux, `6` on macOS).
c_clock_monotonic :: $if @os.macos {
	6
} $else {
	1
}

// Duration is an elapsed time span in nanoseconds.
pub alias Duration = i64

pub nanosecond :: i64(1)
pub microsecond :: i64(1000)
pub millisecond :: i64(1000000)
pub second :: i64(1000000000)
pub minute :: i64(60000000000)
pub hour :: i64(3600000000000)

// nanoseconds returns the duration as an integer number of nanoseconds.
pub fn (d Duration) nanoseconds() i64 {
	return i64(d)
}

// microseconds returns the duration as an integer number of microseconds.
pub fn (d Duration) microseconds() i64 {
	return i64(d) / microsecond
}

// milliseconds returns the duration as an integer number of milliseconds.
pub fn (d Duration) milliseconds() i64 {
	return i64(d) / millisecond
}

// seconds returns the duration as a floating point number of seconds.
pub fn (d Duration) seconds() f64 {
	return f64(i64(d)) / f64(second)
}

// string pretty-prints the duration (h:m:s / m:s.ms / s.ms s / ms.us ms / us.ns us / ns).
pub fn (d Duration) string(a mem.Allocator) string {
	// TODO:push_context { context.@allocator = al; ... } here?
	sign := ''
	t := i64(d)
	if t < 0 {
		sign = '-'
		t = -t
	}
	hh := t / hour
	t = t - hh * hour
	mm := t / minute
	t = t - mm * minute
	ss := t / second
	t = t - ss * second
	ms := t / millisecond
	t = t - ms * millisecond
	us := t / microsecond
	t = t - us * microsecond
	ns := t
	if hh > 0 {
		return '${sign}${hh}:${mm:02d}:${ss:02d}'
	}
	if mm > 0 {
		return '${sign}${mm}:${ss:02d}.${ms:03d}'
	}
	if ss > 0 {
		return '${sign}${ss}.${ms:03d}s'
	}
	if ms > 0 {
		return '${sign}${ms}.${us:03d}ms'
	}
	if us > 0 {
		return '${sign}${us}.${ns:03d}us'
	}
	return '${sign}${ns}ns'
}

// debug returns a detailed breakdown of the duration, e.g. 'Duration: 7days, 1h, 5m, 7s'.
pub fn (d Duration) debug(a mem.Allocator) string {
	res := []string{@allocator: a}
	x := i64(d)
	sign := ''
	if x < 0 {
		sign = '- '
		x = -x
	}
	day :: hour * 24 // TODO: `hour * 24`, not `24 * hour` an untyped int on the left forces 32-bit math
	if x > day {
		xx := x / day
		x = x % day
		res << '${xx}days'
	}
	if x > hour {
		xx := x / hour
		x = x % hour
		res << '${xx}h'
	}
	if x > minute {
		xx := x / minute
		x = x % minute
		res << '${xx}m'
	}
	if x > second {
		xx := x / second
		x = x % second
		res << '${xx}s'
	}
	if x > millisecond {
		xx := x / millisecond
		x = x % millisecond
		res << '${xx}ms'
	}
	if x > microsecond {
		xx := x / microsecond
		x = x % microsecond
		res << '${xx}us'
	}
	if x > 0 {
		res << '${x}ns'
	}
	return 'Duration: ${sign}${res.join(', ', a)}'
}

// sleep pauses execution for `duration` (nanosecond resolution).
pub fn sleep(duration Duration) {
	n := i64(duration)
	if n <= 0 {
		return
	}
	req := timespec{
		tv_sec:  n / second
		tv_nsec: n % second
	}
	rem := timespec{}
	for c_nanosleep(&req, &rem) < 0 {
		if errno() != c_eintr {
			break
		}
		req = rem
	}
}

// sys_mono_now returns a monotonically increasing time in nanoseconds.
pub fn sys_mono_now() u64 {
	ts := timespec{}
	c_clock_gettime(c_clock_monotonic, &ts)
	return u64(ts.tv_sec) * 1000000000 + u64(ts.tv_nsec)
}

// StopWatch measures elapsed time between `start` and `stop`/`elapsed`.
pub struct StopWatch {
	elapsed_ns u64
	start_ns   u64
	end_ns     u64
}

// new_stopwatch returns a `StopWatch` started at the current monotonic time.
pub fn new_stopwatch() StopWatch {
	return StopWatch{
		elapsed_ns: 0
		start_ns:   sys_mono_now()
		end_ns:     0
	}
}

// start (re)starts the stopwatch, keeping any accumulated `elapsed_ns`.
pub fn (sw &StopWatch) start() {
	sw.start_ns = sys_mono_now()
	sw.end_ns = 0
}

// restart restarts the stopwatch and clears accumulated time.
pub fn (sw &StopWatch) restart() {
	sw.start_ns = sys_mono_now()
	sw.end_ns = 0
	sw.elapsed_ns = 0
}

// stop marks the current monotonic time as the end point.
pub fn (sw &StopWatch) stop() {
	sw.end_ns = sys_mono_now()
}

// pause freezes the elapsed time: it adds the current run to `elapsed_ns` and
// clears `start`, so time between `pause` and the next `start` is skipped.
pub fn (sw &StopWatch) pause() {
	if sw.start_ns > u64(0) {
		if sw.end_ns == u64(0) {
			sw.elapsed_ns = sw.elapsed_ns + (sys_mono_now() - sw.start_ns)
		} else {
			sw.elapsed_ns = sw.elapsed_ns + (sw.end_ns - sw.start_ns)
		}
	}
	sw.start_ns = u64(0)
}

// elapsed returns the `Duration` since the last `start`.
pub fn (sw &StopWatch) elapsed() Duration {
	if sw.start_ns > u64(0) {
		if sw.end_ns == u64(0) {
			return Duration(i64(sys_mono_now() - sw.start_ns + sw.elapsed_ns))
		}
		return Duration(i64(sw.end_ns - sw.start_ns + sw.elapsed_ns))
	}
	return Duration(i64(sw.elapsed_ns))
}
