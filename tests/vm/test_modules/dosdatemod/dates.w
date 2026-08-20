$import time
$import time.dos

pub fn packed_date(year int, month int, day int) u16 {
	return dos.make_date(year, month, day)
}

pub fn packed_date_from_filetime(filetime u64) u16 {
	return dos.date_from_unix(time.unix_from_filetime(filetime))
}
