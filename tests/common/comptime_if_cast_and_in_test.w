fn test_int_casts_truncate_like_c() {
	n := 0
	$if u8(300) == 44 {
		n++
	}
	$if i8(200) == -56 {
		n++
	}
	$if u16(-1) == 65535 {
		n++
	}
	$if i64(u32(-1)) == 4294967295 {
		n++
	}
	$if int(2.9) == 2 {
		n++
	}
	$if int(true) == 1 {
		n++
	}
	assert n == 6
}

fn test_float_casts() {
	n := 0
	$if f64(1) / 2 == 0.5 {
		n++
	}
	$if f32(0.1) != 0.1 {
		n++
	}
	assert n == 2
}

fn test_in_compares_by_kind() {
	n := 0
	$if true in [false] {
		n += 10
	}
	$if true in [false, true] {
		n++
	}
	$if 1.5 in [2.5] {
		n += 10
	}
	$if 1.5 in [2.5, 1.5] {
		n++
	}
	$if 'b' !in ['a', 'c'] {
		n++
	}
	assert n == 3
}
