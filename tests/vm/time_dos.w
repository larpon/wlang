$import time
$import time.dos

fn pack_and_unpack() {
	d :: dos.make_date(1995, 9, 10)
	t :: dos.make_time(13, 45, 31)
	assert dos.date_year(d) == 1995
	assert dos.date_month(d) == 9
	assert dos.date_day(d) == 10
	assert dos.time_hour(t) == 13
	assert dos.time_minute(t) == 45
	assert dos.time_second(t) == 30 // two second resolution

	old :: dos.make_date(1970, 1, 1)
	assert dos.date_year(old) == 1980
	assert dos.date_month(old) == 1
	assert dos.date_day(old) == 1
}

fn unix_to_and_from() {
	// 2001-09-09 01:46:40 UTC
	secs :: i64(1000000000)
	dd :: dos.date_from_unix(secs)
	tt :: dos.time_from_unix(secs)
	assert dos.date_year(dd) == 2001
	assert dos.date_month(dd) == 9
	assert dos.date_day(dd) == 9
	assert dos.time_hour(tt) == 1
	assert dos.time_minute(tt) == 46
	assert dos.time_second(tt) == 40
	assert dos.to_unix(dd, tt) == secs

	// MS-DOS epoch
	e :: dos.to_unix(dos.make_date(1980, 1, 1), dos.make_time(0, 0, 0))
	assert e == i64(315532800)
	assert dos.date_year(dos.date_from_unix(e)) == 1980
}

fn civil() {
	assert time.days_from_civil(1970, 1, 1) == i64(0)
	assert time.days_from_civil(2000, 3, 1) == i64(11017)

	// leap day and day before the Unix epoch
	c :: time.civil_from_days(i64(11016))
	assert c.year == 2000
	assert c.month == 2
	assert c.day == 29

	b :: time.civil_from_days(i64(-1))
	assert b.year == 1969
	assert b.month == 12
	assert b.day == 31
}

fn filetime() {
	// 1601-01-01 is FILETIME epoch (everything *before* 1970-01-01 come back as `0`)
	assert time.unix_from_filetime(u64(0)) == i64(0)
	assert time.unix_from_filetime(u64(116444736000000000)) == i64(0)
	assert time.unix_from_filetime(u64(126227808000000000)) == i64(978307200) // 2001-01-01
}

fn main() {
	pack_and_unpack()
	unix_to_and_from()
	civil()
	filetime()
	println('ok')
}
