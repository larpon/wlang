$import archive.zip

fn length_codes() {
	t :: zip.length_code_table()

	for l in 0..zip.c_min_match {
		assert t[l] == u8(0)
	}
	assert t[3] == u8(0)
	assert t[10] == u8(7)
	assert t[11] == u8(8)
	assert t[12] == u8(8)
	assert t[257] == u8(27)
	assert t[zip.c_max_match] == u8(28)

	for l in zip.c_min_match..zip.c_max_match + 1 {
		i :: int(t[l])
		assert i >= 0
		assert i < 29
		base :: int(zip.c_length_base[i])
		span :: 1 << int(zip.c_length_extra[i])
		assert l >= base
		assert l < base + span || l == zip.c_max_match
	}
}

fn dist_codes() {
	t :: zip.dist_code_table()

	assert t[0] == u8(0)
	assert t[1] == u8(1)
	assert t[3] == u8(3)
	assert t[4] == u8(4)

	for d in 1..zip.c_window_size + 1 {
		i := 0
		if d <= 256 {
			i = int(t[d - 1])
		} else {
			i = int(t[256 + ((d - 1) >> 7)])
		}
		assert i >= 0
		assert i < 30
		base :: int(zip.c_dist_base[i])
		span :: 1 << int(zip.c_dist_extra[i])
		assert d >= base
		assert d < base + span
	}
}

fn clen_order() {
	assert zip.c_clen_order[0] == u8(16)
	assert zip.c_clen_order[3] == u8(0)
	assert zip.c_clen_order[18] == u8(15)

	seen := [19]bool{}
	for i in 0..19 {
		v :: int(zip.c_clen_order[i])
		assert v >= 0
		assert v < 19
		assert !seen[v]
		seen[v] = true
	}
}

fn main() {
	length_codes()
	dist_codes()
	clen_order()
}
