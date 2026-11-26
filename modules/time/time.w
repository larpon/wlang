// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

$load './calendar.w'
$load './parse.w'

libc :: $system_library 'libc'
$c libc {
	#include <time.h>
	#include <errno.h>
	$flag .ld -lc
}

// timespec is C `<time.h>` `struct timespec` (`time_t` and `long` are pointer sized on Linux/macOS).
$if @os.windows || @os.wasm32_emcc {
	@[typedef]
	pub struct timespec {
		tv_sec  i64
		tv_nsec i64
	}
} $else {
	@[typedef]
	pub struct timespec {
		tv_sec  isize
		tv_nsec isize
	}
}

fn c_clock_gettime(clk int, ts &timespec) int $foreign libc 'clock_gettime'

fn c_nanosleep(req &timespec, rem &timespec) int $foreign libc 'nanosleep'

// kernel32 for the Windows clocks and `Sleep`, MinGW's `clock_gettime` and `nanosleep` need `libwinpthread-1.dll`
kernel32 :: $system_library 'kernel32'
$c kernel32 {
	#define WIN32_LEAN_AND_MEAN
	#include <windows.h>
	$flag .ld -lkernel32
}

$if @os.windows {
	fn QueryPerformanceCounter(count &u64) int $foreign kernel32

	fn QueryPerformanceFrequency(frequency &u64) int $foreign kernel32

	fn GetSystemTimeAsFileTime(file_time &u64) $foreign kernel32

	fn Sleep(milliseconds u32) $foreign kernel32
}

// c_filetime_unix_epoch is the 1970-01-01 UTC unix epoch in 100 nanosecond `FILETIME` intervals since 1601-01-01.
c_filetime_unix_epoch :: u64(116444736000000000)

fn __clock_gettime(clk int, ts &timespec) {
	$if @os.windows {
		if clk == c_clock_monotonic {
			counter := u64(0)
			frequency := u64(0)
			QueryPerformanceCounter(&counter)
			QueryPerformanceFrequency(&frequency)
			ts.tv_sec = i64(counter / frequency)
			ts.tv_nsec = i64((counter % frequency) * 1000000000 / frequency)
		} else {
			file_time := u64(0)
			GetSystemTimeAsFileTime(&file_time)
			intervals :: file_time - c_filetime_unix_epoch
			ts.tv_sec = i64(intervals / 10000000)
			ts.tv_nsec = i64((intervals % 10000000) * 100)
		}
	} $else {
		c_clock_gettime(clk, ts)
	}
}

// c_eintr is POSIX `EINTR`: a call was interrupted by a signal before it finished.
c_eintr :: 4

fn c_errno_location() &int $foreign libc '__errno_location'

fn c_errno_bsd() &int $foreign libc '__error'

fn c_errno_android() &int $foreign libc '__errno'

fn c_errno_windows() &int $foreign libc '_errno'

fn errno() int {
	$if @os.macos || @os.ios || @os.freebsd || @os.openbsd {
		return c_errno_bsd()[0]
	} $else $if @os.windows {
		return c_errno_windows()[0]
	} $else $if @os.android {
		return c_errno_android()[0]
	} $else {
		return c_errno_location()[0]
	}
}

// c_clock_monotonic is the `CLOCK_MONOTONIC` id (`1` on Linux, `6` on macOS).
c_clock_monotonic :: $if @os.macos || @os.ios {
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
pub infinite :: Duration(i64(9223372036854775807))

// nanoseconds returns the duration as an integer number of nanoseconds.
@[inline]
pub fn (d Duration) nanoseconds() i64 {
	return i64(d)
}

// microseconds returns the duration as an integer number of microseconds.
@[inline]
pub fn (d Duration) microseconds() i64 {
	return i64(d) / microsecond
}

// milliseconds returns the duration as an integer number of milliseconds.
@[inline]
pub fn (d Duration) milliseconds() i64 {
	return i64(d) / millisecond
}

// seconds returns the duration as a floating point number of seconds.
@[inline]
pub fn (d Duration) seconds() f64 {
	return f64(i64(d)) / f64(second)
}

// string pretty-prints the duration (h:m:s / m:s.ms / s.ms s / ms.us ms / us.ns us / ns).
pub fn (d Duration) string(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	sign := ''
	t := i64(d)
	if t < 0 {
		sign = '-'
		t = -t
	}
	hh :: t / hour
	t = t - hh * hour
	mm :: t / minute
	t = t - mm * minute
	ss :: t / second
	t = t - ss * second
	ms :: t / millisecond
	t = t - ms * millisecond
	us :: t / microsecond
	t = t - us * microsecond
	ns :: t
	if hh > 0 {
		return '${sign}${hh}:${mm:02d}:${ss:02d}'@(alloc)
	}
	if mm > 0 {
		return '${sign}${mm}:${ss:02d}.${ms:03d}'@(alloc)
	}
	if ss > 0 {
		return '${sign}${ss}.${ms:03d}s'@(alloc)
	}
	if ms > 0 {
		return '${sign}${ms}.${us:03d}ms'@(alloc)
	}
	if us > 0 {
		return '${sign}${us}.${ns:03d}us'@(alloc)
	}
	return '${sign}${ns}ns'@(alloc)
}

// debug returns a detailed breakdown of the duration, e.g. 'Duration: 7days, 1h, 5m, 7s'.
pub fn (d Duration) debug(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	// the parts only live until they are joined
	ta :: context.temp_allocator
	res := []string{@allocator: ta}
	x := i64(d)
	sign := ''
	if x < 0 {
		sign = '- '
		x = -x
	}
	day :: hour * 24
	if x > day {
		xx := x / day
		x = x % day
		res << '${xx}days'@(ta)
	}
	if x > hour {
		xx := x / hour
		x = x % hour
		res << '${xx}h'@(ta)
	}
	if x > minute {
		xx := x / minute
		x = x % minute
		res << '${xx}m'@(ta)
	}
	if x > second {
		xx := x / second
		x = x % second
		res << '${xx}s'@(ta)
	}
	if x > millisecond {
		xx := x / millisecond
		x = x % millisecond
		res << '${xx}ms'@(ta)
	}
	if x > microsecond {
		xx :: x / microsecond
		x = x % microsecond
		res << '${xx}us'@(ta)
	}
	if x > 0 {
		res << '${x}ns'@(ta)
	}
	return 'Duration: ${sign}${res.join(', ', ta)}'@(alloc)
}

// some *nix system functions (e.g. `C.poll()`, C.epoll_wait()) accept an `int`
// value as *timeout in milliseconds* with the special value `-1` meaning "infinite"
pub fn (d Duration) sys_milliseconds() int {
	if d > 2147483647 * millisecond { // treat 2147483647000001 .. C.INT64_MAX as "infinite"
		return -1
	} else if d <= 0 {
		return 0 // treat negative timeouts as 0 - consistent with Unix behaviour
	} else {
		return int(d / millisecond)
	}
}

// sleep pauses execution for `duration` (nanosecond resolution).
pub fn sleep(duration Duration) {
	n :: i64(duration)
	if n <= 0 {
		return
	}
	$if @os.windows {
		Sleep(u32(n / millisecond))
		return
	}
	req := timespec{
		tv_sec:  isize(n / second)
		tv_nsec: isize(n % second)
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
	__clock_gettime(c_clock_monotonic, &ts)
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

// c_clock_realtime is the `CLOCK_REALTIME` id.
c_clock_realtime :: 0

// return absolute timespec for now()+d
pub fn (d Duration) timespec() timespec {
	ts := timespec{}
	__clock_gettime(c_clock_realtime, &ts)
	d_sec := d / second
	d_nsec := d % second
	ts.tv_sec += isize(d_sec)
	ts.tv_nsec += isize(d_nsec)
	if i64(ts.tv_nsec) > i64(second) {
		ts.tv_nsec -= isize(second)
		ts.tv_sec++
	}
	return ts
}

// NOTE: subset of V's `time.Time`. No local time zones yet
pub struct Time {
	year       int
	month      int
	day        int
	hour       int
	minute     int
	second     int
	nanosecond int
	unix_secs  i64 // seconds since 1970-01-01 00:00:00 UTC
}

// now returns the current UTC `Time`.
pub fn now() Time {
	ts := timespec{}
	__clock_gettime(c_clock_realtime, &ts)
	return unix_nanosecond(ts.tv_sec, int(ts.tv_nsec))
}

// unix_nanosecond returns `Time` `unix` seconds and `nsec` nanoseconds after 1970-01-01 UTC.
pub fn unix_nanosecond(unix i64, nsec int) Time {
	days := unix / c_secs_per_day
	secs := unix % c_secs_per_day
	if secs < i64(0) {
		days = days - i64(1)
		secs = secs + c_secs_per_day
	}
	civil :: civil_from_days(days)
	return Time{
		year:       civil.year
		month:      civil.month
		day:        civil.day
		hour:       int(secs / i64(3600))
		minute:     int((secs % i64(3600)) / i64(60))
		second:     int(secs % i64(60))
		nanosecond: nsec
		unix_secs:  unix
	}
}

// unix returns the seconds since 1970-01-01 00:00:00 UTC.
@[inline]
pub fn (t Time) unix() i64 {
	return t.unix_secs
}

// unix_milli returns the UNIX time with millisecond resolution.
@[inline]
pub fn (t Time) unix_milli() i64 {
	return t.unix() * 1_000 + (i64(t.nanosecond) / 1_000_000)
}

// unix_micro returns the UNIX time with microsecond resolution.
@[inline]
pub fn (t Time) unix_micro() i64 {
	return t.unix() * 1_000_000 + (i64(t.nanosecond) / 1_000)
}

// unix_nano returns the UNIX time with nanosecond resolution.
@[inline]
pub fn (t Time) unix_nano() i64 {
	// TODO: use i128 here? The following expression overflows for years like 3001:
	return t.unix() * 1_000_000_000 + i64(t.nanosecond)
}

// utc returns the current UTC time.
pub fn utc() Time {
	return now()
}

// format_rfc3339 returns a date string in "YYYY-MM-DDTHH:mm:ss.123Z" format (24 hours, see https://www.rfc-editor.org/rfc/rfc3339.html)
// RFC3339 is an Internet profile, based on the ISO 8601 standard for for representation of dates and times using the Gregorian calendar.
// It is intended to improve consistency and interoperability, when representing and using date and time in Internet protocols.
pub fn (t Time) format_rfc3339(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf := [24]u8{}
	buf[4] = `-`
	buf[7] = `-`
	buf[10] = `T`
	buf[13] = `:`
	buf[16] = `:`
	buf[19] = `.`
	buf[23] = `Z`
	int_to_byte_array_no_pad(t.year, &buf[0], 4)
	int_to_byte_array_no_pad(t.month, &buf[5], 2)
	int_to_byte_array_no_pad(t.day, &buf[8], 2)
	int_to_byte_array_no_pad(t.hour, &buf[11], 2)
	int_to_byte_array_no_pad(t.minute, &buf[14], 2)
	int_to_byte_array_no_pad(t.second, &buf[17], 2)
	int_to_byte_array_no_pad(t.nanosecond / 1000000, &buf[20], 3)
	return string{str: &buf[0], len: u32(24)}.clone(alloc)
}

// format_ss_micro returns a date string in "YYYY-MM-DD HH:mm:ss.123456" format (24h).
pub fn (t Time) format_ss_micro(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	buf := [26]u8{}
	buf[4] = `-`
	buf[7] = `-`
	buf[10] = ` `
	buf[13] = `:`
	buf[16] = `:`
	buf[19] = `.`
	int_to_byte_array_no_pad(t.year, &buf[0], 4)
	int_to_byte_array_no_pad(t.month, &buf[5], 2)
	int_to_byte_array_no_pad(t.day, &buf[8], 2)
	int_to_byte_array_no_pad(t.hour, &buf[11], 2)
	int_to_byte_array_no_pad(t.minute, &buf[14], 2)
	int_to_byte_array_no_pad(t.second, &buf[17], 2)
	int_to_byte_array_no_pad(t.nanosecond / 1000, &buf[20], 6)
	return string{str: &buf[0], len: u32(26)}.clone(alloc)
}

// int_to_byte_array_no_pad writes the last `len` decimal digits of `value` to `out`, zero padded.
fn int_to_byte_array_no_pad(value int, out &u8, len int) {
	n := value
	for i := len - 1; i >= 0; i-- {
		out[i] = u8(`0`) + u8(n % 10)
		n = n / 10
	}
}
