pub fn (r &$T) twice() u32 {
	v := r.next()
	return v * 2
}

pub fn (r &$T) hex() string {
	return 'poly'
}

pub fn twice_of(r &$T) u32 {
	return r.twice()
}

pub fn hex(n int) string {
	return 'fn ${n}'
}
