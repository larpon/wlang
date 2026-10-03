fn crc32(s string) u32 {
	crc :u32= 0xffffffff
	for i := 0; i < int(s.len); i++ {
		crc = crc ^ u32(s[i])
		for k := 0; k < 8; k++ {
			if (crc & 1) != 0 {
				crc = (crc >> 1) ^ 0xedb88320
			} else {
				crc = crc >> 1
			}
		}
	}
	return crc ^ 0xffffffff
}

fn test_int_fit_declared_type() {
	shifted :i64: 1 << 40
	assert shifted == 1099511627776
	high :u64: 1 << 63

	assert high == u64(9223372036854775808)

	mask :u32: 0xffffffff
	assert mask == 4294967295
	big :i64: 4294967295
	assert big == 4294967295

	poly :u32: 0xedb88320
	assert poly == 3988292384
	masked :u32: poly & mask
	assert masked == 3988292384

	right :u32: poly >> 1
	assert right == 1994146192

	sum :i64: (1 << 33) + (1 << 33)
	assert sum == 17179869184
	assert crc32('abc') == 891568578
	println('${shifted} ${high} ${mask} ${big} ${masked} ${right} ${sum} ${crc32('abc')}')
}
