$import hash.crc

fn put_be32(out []u8, v int) []u8 {
	res := out
	res << u8((v >> 24) & 0xff)
	res << u8((v >> 16) & 0xff)
	res << u8((v >> 8) & 0xff)
	res << u8(v & 0xff)
	return res
}

fn put_be32u(out []u8, v u32) []u8 {
	res := out
	res << u8((v >> 24) & 0xff)
	res << u8((v >> 16) & 0xff)
	res << u8((v >> 8) & 0xff)
	res << u8(v & 0xff)
	return res
}

fn put_chunk(out []u8, kind string, body []u8) []u8 {
	res := put_be32(out, int(body.len))
	start :: int(res.len)
	for i := 0; i < int(kind.len); i++ {
		res << kind[i]
	}
	for i := 0; i < int(body.len); i++ {
		res << body[i]
	}
	return put_be32u(res, crc.crc32(&u8(res.data) + start, int(res.len) - start))
}

fn zlib_stored(raw []u8) []u8 {
	out := []u8{}
	out << u8(0x78)
	out << u8(0x01)
	n :: int(raw.len)
	pos := 0
	for {
		chunk := n - pos
		if chunk > 65535 {
			chunk = 65535
		}
		last :: if pos + chunk >= n { 1 } else { 0 }
		out << u8(last)
		out << u8(chunk & 0xff)
		out << u8((chunk >> 8) & 0xff)
		out << u8((chunk ^ 0xffff) & 0xff)
		out << u8(((chunk ^ 0xffff) >> 8) & 0xff)
		for i := 0; i < chunk; i++ {
			out << raw[pos + i]
		}
		pos = pos + chunk
		if last == 1 {
			break
		}
	}
	a := 1
	b := 0
	for i := 0; i < n; i++ {
		a = (a + int(raw[i])) % 65521
		b = (b + a) % 65521
	}
	adler :: (b << 16) | a
	out << u8((adler >> 24) & 0xff)
	out << u8((adler >> 16) & 0xff)
	out << u8((adler >> 8) & 0xff)
	out << u8(adler & 0xff)
	return out
}

fn rgb_only(pal []u8) []u8 {
	out := []u8{}
	for i := 0; i < int(pal.len); i = i + 4 {
		out << pal[i]
		out << pal[i + 1]
		out << pal[i + 2]
	}
	return out
}

// png_indexed returns a complete PNG of `w` x `h` palette indices `pal` = three bytes per color
// `transparent` is index drawn as nothing, or -1 if image is fully opaque.
fn png_indexed(w int, h int, pixels []u8, pal []u8, transparent int) []u8 {
	out := []u8{}
	out << u8(0x89)
	out << u8(80)
	out << u8(78)
	out << u8(71)
	out << u8(13)
	out << u8(10)
	out << u8(26)
	out << u8(10)
	ihdr := []u8{}
	ihdr << u8((w >> 24) & 0xff)
	ihdr << u8((w >> 16) & 0xff)
	ihdr << u8((w >> 8) & 0xff)
	ihdr << u8(w & 0xff)
	ihdr << u8((h >> 24) & 0xff)
	ihdr << u8((h >> 16) & 0xff)
	ihdr << u8((h >> 8) & 0xff)
	ihdr << u8(h & 0xff)
	ihdr << u8(8) // bit depth
	ihdr << u8(3) // color type: palette
	ihdr << u8(0)
	ihdr << u8(0)
	ihdr << u8(0)
	res := put_chunk(out, 'IHDR', ihdr)
	res = put_chunk(res, 'PLTE', pal)
	if transparent >= 0 {
		trns := []u8{}
		for i := 0; i <= transparent; i++ {
			trns << if i == transparent { u8(0) } else { u8(255) }
		}
		res = put_chunk(res, 'tRNS', trns)
	}
	raw := []u8{}
	for y := 0; y < h; y++ {
		raw << u8(0) // filter: none
		for x := 0; x < w; x++ {
			raw << pixels[y * w + x]
		}
	}
	res = put_chunk(res, 'IDAT', zlib_stored(raw))
	return put_chunk(res, 'IEND', []u8{})
}
