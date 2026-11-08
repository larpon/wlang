$import time

fn test_parse_rfc3339_utc() {
	t := time.parse_rfc3339('1979-05-27T07:32:00Z')!
	assert t.year == 1979
	assert t.month == 5
	assert t.day == 27
	assert t.hour == 7
	assert t.minute == 32
	assert t.second == 0
	assert t.nanosecond == 0
}

fn test_parse_rfc3339_offset_and_fraction() {
	t := time.parse_rfc3339('1979-05-27 00:32:00.999999-07:00')!
	assert t.hour == 7
	assert t.minute == 32
	assert t.nanosecond == 999999000
	lower := time.parse_rfc3339('1979-05-27t07:32:00.1234567891z')!
	assert lower.nanosecond == 123456789
}

fn test_parse_rfc3339_leap_day() {
	t := time.parse_rfc3339('2000-02-29T00:00:00Z')!
	assert t.day == 29
	assert time.days_in_month(1900, 2) == 28
	assert time.is_leap_year(2024)
}

fn test_parse_rfc3339_invalid() {
	invalid := [
		'1979-05-27',
		'1979-13-27T07:32:00Z',
		'1979-02-29T07:32:00Z',
		'1979-05-32T07:32:00Z',
		'1979-05-27T24:00:00Z',
		'1979-05-27T07:60:00Z',
		'1979-05-27T07:32:61Z',
		'1979-05-27T07:32:00',
		'1979-05-27T07:32:00.Z',
		'1979-05-27T07:32:00+24:00',
		'1979-05-27T07:32:00+01:60',
		'1979-05-27X07:32:00Z',
		'1979-05-27T07:32:00Zx',
		'197a-05-27T07:32:00Z',
	]
	for s in invalid {
		time.parse_rfc3339(s) or { continue }
		assert false, s
	}
}
