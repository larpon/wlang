// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import time

pub c_date_len :: 29 // length of IMF-fixdate

c_min_date_secs :: i64(-62167219200) // 0000-01-01 00:00:00 UTC
c_max_date_secs :: i64(253402300799) // 9999-12-31 23:59:59 UTC

fn two_digits(dst &u8, at int, v int) {
	dst[at] = u8(`0`) + u8(v / 10)
	dst[at + 1] = u8(`0`) + u8(v % 10)
}

// format_date formats `secs`, clamped to years 0000 to 9999, into `dst` as an IMF-fixdate like `Sun, 06 Nov 1994 08:49:37 GMT`.
// format_date returns the actual length written, or `0`.
pub fn format_date(secs i64, dst &u8, dst_cap int) int {
	if dst_cap < c_date_len {
		return 0
	}

	clamped := secs
	if clamped < c_min_date_secs {
		clamped = c_min_date_secs
	} else if clamped > c_max_date_secs {
		clamped = c_max_date_secs
	}
	days := clamped / i64(86400)
	rem := clamped % i64(86400)
	if rem < i64(0) {
		rem = rem + i64(86400)
		days = days - i64(1)
	}
	civil :: time.civil_from_days(days)

	weekday :: int(((days % i64(7)) + i64(11)) % i64(7))
	day_names :: 'SunMonTueWedThuFriSat'
	month_names :: 'JanFebMarAprMayJunJulAugSepOctNovDec'

	mem.memcpy(dst, day_names.str + weekday * 3, isize(3))
	dst[3] = u8(`,`)
	dst[4] = u8(` `)
	two_digits(dst, 5, civil.day)
	dst[7] = u8(` `)
	mem.memcpy(dst + 8, month_names.str + (civil.month - 1) * 3, isize(3))
	dst[11] = u8(` `)
	two_digits(dst, 12, civil.year / 100)
	two_digits(dst, 14, civil.year % 100)
	dst[16] = u8(` `)
	two_digits(dst, 17, int(rem / i64(3600)))
	dst[19] = u8(`:`)
	two_digits(dst, 20, int((rem / i64(60)) % i64(60)))
	dst[22] = u8(`:`)
	two_digits(dst, 23, int(rem % i64(60)))
	dst[25] = u8(` `)
	dst[26] = u8(`G`)
	dst[27] = u8(`M`)
	dst[28] = u8(`T`)
	return c_date_len
}

pub struct DateCache {
	secs i64
	len  int
	buf  [c_date_len]u8
}

// date_now returns the IMF-fixdate for `secs`.
pub fn (d &DateCache) date_now(secs i64) string {
	if secs != d.secs || d.len == 0 {
		d.len = format_date(secs, &d.buf[0], c_date_len)
		d.secs = secs
	}
	return raw_str(&d.buf[0], d.len)
}
