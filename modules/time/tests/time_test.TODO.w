$import time

fn test_unix_nanosecond() {
	// 1980-07-11 21:23:42.123456789 UTC
	t := time.unix_nanosecond(i64(332198622), 123456789)
	assert t.year == 1980
	assert t.month == 7
	assert t.day == 11
	assert t.hour == 21
	assert t.minute == 23
	assert t.second == 42
	assert t.nanosecond == 123456789
	assert t.unix() == i64(332198622)
}

fn test_unix_epoch_and_before() {
	e := time.unix_nanosecond(i64(0), 0)
	assert e.year == 1970
	assert e.month == 1
	assert e.day == 1
	assert e.hour == 0
	b := time.unix_nanosecond(i64(-1), 0)
	assert b.year == 1969
	assert b.month == 12
	assert b.day == 31
	assert b.hour == 23
	assert b.minute == 59
	assert b.second == 59
}

fn test_format_rfc3339() {
	t := time.unix_nanosecond(i64(332198622), 123456789)
	utc_res := t.format_rfc3339()
	assert utc_res == '1980-07-11T21:23:42.123Z'
	assert utc_res.ends_with('23:42.123Z')
	assert utc_res.starts_with('1980-07-1')
	assert utc_res.contains('T')
}

fn test_now() {
	n := time.now()
	// NOTE: after this was written
	assert n.unix() > i64(1790000000)
	assert n.year >= 2026
	assert n.month >= 1 && n.month <= 12
	assert n.format_rfc3339().len == 24
}

fn main() {
	test_unix_nanosecond()
	test_unix_epoch_and_before()
	test_format_rfc3339()
	test_now()
}
