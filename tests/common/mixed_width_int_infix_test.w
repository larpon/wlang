struct Wide {
	u u64
	i i64
}

fn test_narrow_left_wide_right_bitwise() {
	d := [u32(1), 2]
	w := Wide{}
	w.u = d[0] | (u64(d[1]) << 32)
	assert w.u == 8589934593
	w.u = u32(1) ^ (u64(1) << 40)
	assert w.u == 1099511627777
	w.u = u32(0xffffffff) & u64(0x1ffffffff)
	assert w.u == 0xffffffff
	d.free()
}

fn test_narrow_left_wide_right_arithmetic() {
	a := u32(0xffffffff)
	w := Wide{}
	w.u = a + u64(1)
	assert w.u == 4294967296
	w.u = a * u64(2)
	assert w.u == 8589934590
	w.u = u32(3) - u64(5)
	assert w.u == 18446744073709551614
	w.i = i32(-7) / i64(2)
	assert w.i == -3
	w.i = i32(-7) % i64(4)
	assert w.i == -3
	w.i = i32(2147483647) + i64(1)
	assert w.i == 2147483648
}

fn test_shift_keeps_left_kind() {
	w := Wide{}
	w.u = u32(3) << 31
	assert w.u == 2147483648
}

fn test_narrow_left_wide_right_into_heap_struct() {
	d := [u32(1), 2]
	w := &Wide{}
	w.u = d[0] | (u64(d[1]) << 32)
	assert w.u == 8589934593
	context.@allocator.free(w)
	d.free()
}
