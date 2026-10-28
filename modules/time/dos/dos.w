// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// A (pure) W module for dealing with packed MS-DOS date and time.
//
// Commonly used in the FAT filesystem, but also found in archive formats such as `.zip`, `.lha`.
//
// A date is a `u16` of `year-1980:7 | month:4 | day:5`, a time a `u16` of `hour:5 | minute:6 | second/2:5`.
//
// Example:
// ```w
// $import time.dos
//
// fn main() {
//   d :: dos.make_date(1995, 9, 10)
//   println('${dos.date_year(d)}') // 1995
//   println('${dos.to_unix(d, dos.make_time(13, 45, 30))}')
// }
// ```
$import time

// c_epoch_year the first year that MS-DOS dates can express
c_epoch_year :: 1980

// make_time makes an MS-DOS timestamp from normal (wall clock) time.
//
// NOTE: Seconds actually have a two second resolution in MS-DOS format...
pub fn make_time(hour int, minute int, second int) u16 {
	h :: clamp_int(hour, 0, 23)
	m :: clamp_int(minute, 0, 59)
	s :: clamp_int(second, 0, 59)
	return u16((h << 11) | (m << 5) | (s >> 1))
}

// make_date makes a MS-DOS format data from a (Gregorian) calendar date.
//
// NOTE: Dates before 1980 is not a thing in MS-DOS format so we clamp to 1980-01-01.
pub fn make_date(year int, month int, day int) u16 {
	y :: clamp_int(year - c_epoch_year, 0, 127)
	m :: clamp_int(month, 1, 12)
	d :: clamp_int(day, 1, 31)
	return u16((y << 9) | (m << 5) | d)
}

// time_hour returns hour of a packed MS-DOS timestamp.
@[inline]
pub fn time_hour(t u16) int {
	return int(t >> u16(11)) & 31
}

// time_minute returns minute of a packed MS-DOS timestamp.
@[inline]
pub fn time_minute(t u16) int {
	return int(t >> u16(5)) & 63
}

// time_second returns second of a packed MS-DOS timestamp (always even).
@[inline]
pub fn time_second(t u16) int {
	return (int(t) & 31) * 2
}

// date_year returns year of a packed MS-DOS date.
@[inline]
pub fn date_year(d u16) int {
	return int(d >> u16(9)) + c_epoch_year
}

// date_month returns month (1-12) of a packed MS-DOS date.
@[inline]
pub fn date_month(d u16) int {
	return int(d >> u16(5)) & 15
}

// date_day returns day of month of a packed MS-DOS date.
@[inline]
pub fn date_day(d u16) int {
	return int(d) & 31
}

// to_unix returns the UTC Unix timestamp of a packed MS-DOS `date` and `t` (timestamp) pair.
pub fn to_unix(date u16, t u16) i64 {
	days :: time.days_from_civil(date_year(date), date_month(date), date_day(date))
	secs :: i64(time_hour(t)) * i64(3600) + i64(time_minute(t)) * i64(60) + i64(time_second(t))
	return days * time.c_secs_per_day + secs
}

// date_from_unix returns the MS-DOS date for the UTC Unix timestamp `secs`.
//
// NOTE: Timestamps before 1980 clamp to 1980-01-01 (earliest date in MS-DOS format)
pub fn date_from_unix(secs i64) u16 {
	days := secs / time.c_secs_per_day
	if secs < i64(0) && secs % time.c_secs_per_day != i64(0) {
		days = days - i64(1)
	}
	c :: time.civil_from_days(days)
	return make_date(c.year, c.month, c.day)
}

// time_from_unix returns a MS-DOS time of day converted from the UTC Unix timestamp in `secs`.
pub fn time_from_unix(secs i64) u16 {
	rem := secs % time.c_secs_per_day
	if rem < i64(0) {
		rem = rem + time.c_secs_per_day
	}
	return make_time(int(rem / i64(3600)), int((rem / i64(60)) % i64(60)), int(rem % i64(60)))
}

// clamp_int returns `v` clamped between `lo .. hi`.
fn clamp_int(v int, lo int, hi int) int {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}
