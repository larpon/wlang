// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// parse_rfc3339 returns the UTC `Time` of the RFC 3339 date-time string `s`
// ("YYYY-MM-DDTHH:MM:SS[.fraction](Z|+HH:MM|-HH:MM)"), or an error if `s` is not valid.
// The date/time separator can also be `t` or a space, and the UTC designator `z`.
pub fn parse_rfc3339(s string) !Time {
	if s.len < u32(20) {
		return error('time.parse_rfc3339: "${s}" is too short for an RFC 3339 date-time'@error)
	}
	if s[4] != `-` || s[7] != `-` || s[13] != `:` || s[16] != `:` {
		return error('time.parse_rfc3339: "${s}" has misplaced separators'@error)
	}
	if s[10] != `T` && s[10] != `t` && s[10] != ` ` {
		return error('time.parse_rfc3339: "${s}" has an invalid date/time separator'@error)
	}
	year := parse_digits(s, 0, 4) or { return error('time.parse_rfc3339: "${s}" has an invalid year'@error) }
	month := parse_digits(s, 5, 2) or { return error('time.parse_rfc3339: "${s}" has an invalid month'@error) }
	day := parse_digits(s, 8, 2) or { return error('time.parse_rfc3339: "${s}" has an invalid day'@error) }
	hours := parse_digits(s, 11, 2) or { return error('time.parse_rfc3339: "${s}" has an invalid hour'@error) }
	minutes := parse_digits(s, 14, 2) or {
		return error('time.parse_rfc3339: "${s}" has an invalid minute'@error)
	}
	seconds := parse_digits(s, 17, 2) or {
		return error('time.parse_rfc3339: "${s}" has an invalid second'@error)
	}
	if month < 1 || month > 12 {
		return error('time.parse_rfc3339: month ${month} in "${s}" is not between 01 and 12'@error)
	}
	if day < 1 || day > days_in_month(year, month) {
		return error('time.parse_rfc3339: day ${day} in "${s}" is not in month ${month} of ${year}'@error)
	}
	// a second of 60 is a leap second
	if hours > 23 || minutes > 59 || seconds > 60 {
		return error('time.parse_rfc3339: "${s}" has a time out of range'@error)
	}
	i := 19
	nanoseconds := 0
	if s[i] == `.` {
		i++
		digits := 0
		for i < int(s.len) && s[i].is_digit() {
			// digits beyond nanoseconds precision are truncated
			if digits < 9 {
				nanoseconds = nanoseconds * 10 + int(s[i] - `0`)
			}
			digits++
			i++
		}
		if digits == 0 {
			return error('time.parse_rfc3339: "${s}" has an empty fraction of a second'@error)
		}
		for digits < 9 {
			nanoseconds *= 10
			digits++
		}
	}
	offset_secs := 0
	if i < int(s.len) && (s[i] == `Z` || s[i] == `z`) {
		i++
	} else if i + 6 == int(s.len) && (s[i] == `+` || s[i] == `-`) && s[i + 3] == `:` {
		offset_hour := parse_digits(s, i + 1, 2) or {
			return error('time.parse_rfc3339: "${s}" has an invalid offset hour'@error)
		}
		offset_minute := parse_digits(s, i + 4, 2) or {
			return error('time.parse_rfc3339: "${s}" has an invalid offset minute'@error)
		}
		if offset_hour > 23 || offset_minute > 59 {
			return error('time.parse_rfc3339: "${s}" has an offset out of range'@error)
		}
		offset_secs = offset_hour * 3600 + offset_minute * 60
		if s[i] == `-` {
			offset_secs = -offset_secs
		}
		i += 6
	} else {
		return error('time.parse_rfc3339: "${s}" has no valid time offset'@error)
	}
	if i != int(s.len) {
		return error('time.parse_rfc3339: "${s}" has trailing characters'@error)
	}
	unix_secs := days_from_civil(year, month, day) * i64(86400) + i64(hours * 3600 + minutes * 60 + seconds) - i64(offset_secs)
	return unix_nanosecond(unix_secs, nanoseconds)
}

// is_leap_year returns `true` if `year` is a leap year in the Gregorian calendar.
pub fn is_leap_year(year int) bool {
	return year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
}

// days_in_month returns the number of days in `month` (1-12) of `year`.
pub fn days_in_month(year int, month int) int {
	if month == 2 {
		return if is_leap_year(year) { 29 } else { 28 }
	}
	if month == 4 || month == 6 || month == 9 || month == 11 {
		return 30
	}
	return 31
}

fn parse_digits(s string, start int, count int) ?int {
	value := 0
	for i in start..start + count {
		if i >= int(s.len) || !s[i].is_digit() {
			return none
		}
		value = value * 10 + int(s[i] - `0`)
	}
	return value
}
