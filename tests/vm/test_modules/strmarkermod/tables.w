c_slots :: 8

pub struct Table {
	slot [c_slots]u16
}

pub fn fail(n int) ! {
	return error('slot ${n} of ${c_slots} is taken'@error)
}
