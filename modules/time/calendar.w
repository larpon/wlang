// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Proleptic Gregorian calendar arithmetic, conversions between foreign epochs and Unix seconds etc.

// c_days_per_era number of days in the 400 year Gregorian cycle
c_days_per_era :: i64(146097)

pub c_secs_per_day :: i64(86400)

// c_filetime_epoch is the number of 100 nanosecond ticks between 1601-01-01 and 1970-01-01
c_filetime_epoch :: u64(116444736000000000)

// Civil represents a proleptic Gregorian calendar date.
pub struct Civil {
	year  int
	month int // 1-12
	day   int // 1-31
}

// days_from_civil returns the days between 1970-01-01 and `y-m-d`.
//
// Howard Hinnant algorithm but shifted to start in March so leap day is in end of year.
pub fn days_from_civil(y int, m int, d int) i64 {
	yy := i64(y)
	if m <= 2 {
		yy = yy - i64(1)
	}
	era := yy / i64(400)
	if yy < i64(0) && yy % i64(400) != i64(0) {
		era = era - i64(1)
	}
	yoe :: yy - era * i64(400)
	mp :: if m > 2 { i64(m) - i64(3) } else { i64(m) + i64(9) }
	doy :: (i64(153) * mp + i64(2)) / i64(5) + i64(d) - i64(1)
	doe :: yoe * i64(365) + yoe / i64(4) - yoe / i64(100) + doy
	return era * c_days_per_era + doe - i64(719468)
}

// civil_from_days returns the calendar date `days` after 1970-01-01.
//
// See also: `days_from_civil`
pub fn civil_from_days(days i64) Civil {
	z :: days + i64(719468)
	era := z / c_days_per_era
	if z < i64(0) && z % c_days_per_era != i64(0) {
		era = era - i64(1)
	}
	doe :: z - era * c_days_per_era
	yoe :: (doe - doe / i64(1460) + doe / i64(36524) - doe / i64(146096)) / i64(365)
	y := yoe + era * i64(400)
	doy :: doe - (i64(365) * yoe + yoe / i64(4) - yoe / i64(100))
	mp :: (i64(5) * doy + i64(2)) / i64(153)
	d :: doy - (i64(153) * mp + i64(2)) / i64(5) + i64(1)
	m :: if mp < i64(10) { mp + i64(3) } else { mp - i64(9) }
	if m <= i64(2) {
		y = y + i64(1)
	}
	return Civil{
		year:  int(y)
		month: int(m)
		day:   int(d)
	}
}

// unix_from_filetime returns the UTC Unix timestamp of a Windows FILETIME value.
//
// NOTE: Stamps before 1970 return `0`
pub fn unix_from_filetime(t u64) i64 {
	if t < c_filetime_epoch {
		return i64(0)
	}
	return i64((t - c_filetime_epoch) / u64(10000000))
}
