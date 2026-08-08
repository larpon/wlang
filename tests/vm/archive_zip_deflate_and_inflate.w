$import mem
$import hash.crc
$import archive.zip

fn deflate_and_inflate(src []u8, level int, al mem.Allocator) ! {
	comp := zip.deflate_bytes(src, allocator: al, level: level)!
	back := zip.inflate_bytes(comp, allocator: al)!
	assert back.len == src.len
	for i in 0..back.len {
		assert back[i] == src[i]
	}
	assert crc.crc32_bytes(back) == crc.crc32_bytes(src)
	comp.free()
	back.free()
}

fn run(al mem.Allocator) ! {
	empty := []u8{}
	one := []u8{len: 1, init: 65}

	runs := []u8{len: 40000, init: 97}

	text := []u8{len: 1500}
	pattern :: 'the quick brown fox jumps over the lazy dog. '
	for i in 0..1500 {
		text[i] = pattern.at(i % int(pattern.len))
	}

	noise := []u8{len: 1200}
	seed := u32(0x12345678)
	for i in 0..1200 {
		seed = seed ^ (seed << u32(13))
		seed = seed ^ (seed >> u32(17))
		seed = seed ^ (seed << u32(5))
		noise[i] = u8(seed)
	}

	deflate_and_inflate(empty, 6, al)!
	deflate_and_inflate(one, 6, al)!
	deflate_and_inflate(runs, 1, al)!

	levels :: [0, 1, 4, 6, 9]
	for level in levels {
		deflate_and_inflate(text, level, al)!
		deflate_and_inflate(noise, level, al)!
	}

	empty.free()
	one.free()
	runs.free()
	text.free()
	noise.free()
}

fn main() {
	al := mem.default_allocator()
	run(al) or { panic(err.msg()) }
}
