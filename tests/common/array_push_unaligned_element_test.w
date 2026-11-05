$test {
	w_flags: -cc gcc -cflags -fsanitize=alignment -cflags -fno-sanitize-recover
}

struct PaddedBytes {
	pad   u8
	bytes [8]u8
	tail  [4]u8
}

fn test_push_of_unaligned_elements() {
	s :: PaddedBytes{
		pad:   1
		bytes: [8]u8{init: 3}
		tail:  [4]u8{init: 5}
	}
	eights := [][8]u8{}
	eights << s.bytes
	eights << s.bytes
	fours := [][4]u8{}
	fours << s.tail
	assert eights[1][7] == 3
	assert fours[0][3] == 5
	eights.free()
	fours.free()
}
