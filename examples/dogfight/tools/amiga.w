// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import archive.lha
$import encoding.binary
$import os
$import strings

// NOTE: Everything Amiga is big endian

// lha_entry returns the archive member whose base name is `want`, unpacked and CRC checked.
fn lha_entry(archive []u8, want string) ![]u8 {
	r :: lha.new_bytes_reader(archive)!
	defer {
		r.free()
	}
	for i in 0..r.len() {
		e :: r.entry(i)!
		if e.is_dir || os.base(e.name) != want {
			continue
		}
		return r.extract_to_bytes(i)!
	}
	return error('${want} is not in the archive')
}

// Amiga load file hunk
hunk_code :: 0x3e9
hunk_data :: 0x3ea
hunk_bss :: 0x3eb
hunk_reloc32 :: 0x3ec
hunk_symbol :: 0x3f0
hunk_debug :: 0x3f1
hunk_end :: 0x3f2
hunk_header :: 0x3f3
hunk_reloc32short :: 0x3fc

fn hunk_bytes(data []u8, want int) ![]u8 {
	if int(binary.read_be_u32(data, 0)) != hunk_header {
		return error('not an Amiga load file')
	}
	p := 4
	// Skip library names
	for {
		n :: int(binary.read_be_u32(data, p))
		p = p + 4
		if n == 0 {
			break
		}
		p = p + n * 4
	}
	first :: int(binary.read_be_u32(data, p + 4))
	last :: int(binary.read_be_u32(data, p + 8))
	p = p + 12 + (last - first + 1) * 4
	index := 0
	for p < int(data.len) {
		t :: int(binary.read_be_u32(data, p)) & 0x3fffffff
		if t == hunk_end {
			p = p + 4
			index = index + 1
			continue
		}
		if t == hunk_code || t == hunk_data {
			n :: int(binary.read_be_u32(data, p + 4)) & 0x3fffffff
			body :: p + 8
			if index == want {
				out := []u8{len: n * 4}
				for k := 0; k < n * 4; k++ {
					out[k] = data[body + k]
				}
				return out
			}
			p = body + n * 4
			continue
		}
		if t == hunk_bss {
			p = p + 8
			continue
		}
		if t == hunk_reloc32 {
			p = p + 4
			for {
				n :: int(binary.read_be_u32(data, p))
				if n == 0 {
					p = p + 4
					break
				}
				p = p + 8 + n * 4
			}
			continue
		}
		if t == hunk_reloc32short {
			p = p + 4
			for {
				n :: int(binary.read_be_u16(data, p))
				if n == 0 {
					p = p + 2
					break
				}
				p = p + 4 + n * 2
			}
			if (p & 3) != 0 {
				p = p + 2
			}
			continue
		}
		if t == hunk_symbol {
			p = p + 4
			for {
				n :: int(binary.read_be_u32(data, p))
				if n == 0 {
					p = p + 4
					break
				}
				p = p + 4 + n * 4 + 4
			}
			continue
		}
		if t == hunk_debug {
			n :: int(binary.read_be_u32(data, p + 4))
			p = p + 8 + n * 4
			continue
		}
		return error('unhandled hunk block ${t} at ${p}')
	}
	return error('no hunk ${want}')
}

// AMOS banks

// An AMOS memory bank stored in a hunk starts with a longword of `0x80000000 | length`,
// a word of bank number, a word of flags and then eight characters of name: `Sprites`, `Icons`, `Datas` or `Pac.Pic.`.
amos_bank_data :: 16

// bank_name returns the eight character name of an AMOS bank.
fn bank_name(b []u8) string {
	sb := strings.new_builder(9)
	for i := 8; i < 16; i++ {
		if b[i] <= u8(32) {
			break
		}
		sb.write_byte(b[i])
	}
	return sb.clone()
}

// amiga_palette returns four bytes per color - red, green, blue, alpha - for `n` colors of Amiga `0x0rgb` words read from `b` at `p`.
fn amiga_palette(b []u8, p int, n int) []u8 {
	pal := []u8{}
	for i := 0; i < n; i++ {
		v :: int(binary.read_be_u16(b, p + i * 2))
		pal << u8(((v >> 8) & 15) * 17)
		pal << u8(((v >> 4) & 15) * 17)
		pal << u8((v & 15) * 17)
		pal << u8(255)
	}
	return pal
}

fn planes_to_indices(b []u8, p int, words int, h int, depth int) []u8 {
	w :: words * 16
	px := []u8{len: w * h}
	for pl := 0; pl < depth; pl++ {
		for y := 0; y < h; y++ {
			row :: p + (pl * h + y) * words * 2
			for wd := 0; wd < words; wd++ {
				v :: int(binary.read_be_u16(b, row + wd * 2))
				for bit := 0; bit < 16; bit++ {
					if (v & (1 << (15 - bit))) != 0 {
						x :: wd * 16 + bit
						px[y * w + x] = px[y * w + x] | u8(1 << pl)
					}
				}
			}
		}
	}
	return px
}

struct Image {
	w     int
	h     int
	hot_x int
	hot_y int
	depth int
	px    []u8
}

fn free_image(im &Image) {
	im.px.free()
}

struct Bank {
	images  []Image
	palette []u8
}

fn free_bank(b &Bank) {
	for i := 0; i < int(b.images.len); i++ {
		free_image(&b.images[i])
	}
	b.images.free()
	b.palette.free()
}

// read_sprite_bank decodes an AMOS sprite or icon bank.
fn read_sprite_bank(b []u8) !Bank {
	count :: int(binary.read_be_u16(b, amos_bank_data))
	if count <= 0 || count > 4096 {
		return error('implausible image count ${count}')
	}
	lengths := []int{len: count}
	total := 0
	for i := 0; i < count; i++ {
		lengths[i] = int(binary.read_be_u16(b, amos_bank_data + 4 + i * 8))
		total = total + lengths[i]
	}
	pal_at :: amos_bank_data + 2 + count * 8
	data_at :: int(b.len) - total
	if data_at != pal_at + 64 + 6 {
		lengths.free()
		return error('unexpected gap, palette at ${pal_at}, data at ${data_at}')
	}
	images := []Image{}
	p := data_at
	for i := 0; i < count; i++ {
		words :: int(binary.read_be_u16(b, p))
		h :: int(binary.read_be_u16(b, p + 2))
		depth :: int(binary.read_be_u16(b, p + 4))
		need :: 10 + words * h * depth * 2
		if words <= 0 || h <= 0 || depth <= 0 || depth > 5 || need > lengths[i] {
			lengths.free()
			return error('image ${i} looks wrong: ${words}x${h} depth ${depth} in ${lengths[i]} bytes')
		}
		images << Image{
			w:     words * 16
			h:     h
			hot_x: int(binary.read_be_u16(b, p + 6))
			hot_y: int(binary.read_be_u16(b, p + 8))
			depth: depth
			px:    planes_to_indices(b, p + 10, words, h, depth)
		}
		p = p + lengths[i]
	}
	lengths.free()
	return Bank{
		images:  images
		palette: amiga_palette(b, pal_at, 32)
	}
}

fn read_palette_bank(b []u8, n int) []u8 {
	return amiga_palette(b, amos_bank_data, n)
}

// Pac.Pic.

// `Pac.Pic.` bank is a screen saved by the AMOS Compact extension's `Pack`
pacpic_screen_magic :: 0x12031990
pacpic_picture_magic :: 0x06071963

pacpic_palette_at :: 26
pacpic_picture_at :: 90
pacpic_picdata_at :: 24

struct Picture {
	w       int
	h       int
	depth   int
	px      []u8
	palette []u8
}

fn free_picture(p &Picture) {
	p.px.free()
	p.palette.free()
}

// read_pacpic decodes a `Pac.Pic.` bank into palette indices.
fn read_pacpic(b []u8) !Picture {
	if int(binary.read_be_u32(b, amos_bank_data)) != pacpic_screen_magic {
		return error('not a Pac.Pic. bank')
	}
	pic :: amos_bank_data + pacpic_picture_at
	if int(binary.read_be_u32(b, pic)) != pacpic_picture_magic {
		return error('no Pac.Pic. picture header')
	}
	bytes_per_line :: int(binary.read_be_u16(b, pic + 8))
	bands :: int(binary.read_be_u16(b, pic + 10))
	lines :: int(binary.read_be_u16(b, pic + 12))
	depth :: int(binary.read_be_u16(b, pic + 14))
	if bytes_per_line <= 0 || bands <= 0 || lines <= 0 || depth <= 0 || depth > 6 {
		return error('Pac.Pic. header looks wrong: ${bytes_per_line} bytes, ${bands}x${lines}, depth ${depth}')
	}
	h :: bands * lines
	w :: bytes_per_line * 8
	plane_size :: bytes_per_line * h

	// stream offsets are counted from the header
	picptr := pic + pacpic_picdata_at
	rleptr := pic + int(binary.read_be_u32(b, pic + 16))
	ptsptr := pic + int(binary.read_be_u32(b, pic + 20))
	if rleptr >= int(b.len) || ptsptr >= int(b.len) {
		return error('Pac.Pic. stream offsets past the end of the bank')
	}

	planes := []u8{len: depth * plane_size}

	rrbit := 6
	rbit := 7
	picbyte := int(b[picptr])
	picptr = picptr + 1
	rlebyte := int(b[rleptr])
	rleptr = rleptr + 1
	if (int(b[ptsptr]) & 0x80) != 0 {
		rlebyte = int(b[rleptr])
		rleptr = rleptr + 1
	}
	dd := 0
	lump_start := 0
	lump_offset := 0
	for pl := 0; pl < depth; pl++ {
		lump_start = pl * plane_size
		for band := 0; band < bands; band++ {
			lump_offset = lump_start
			for col := 0; col < bytes_per_line; col++ {
				dd = lump_offset
				for line := 0; line < lines; line++ {
					if (rlebyte & (1 << rbit)) != 0 {
						picbyte = int(b[picptr])
						picptr = picptr + 1
					}
					rbit = rbit - 1
					planes[dd] = u8(picbyte)
					dd = dd + bytes_per_line
					if rbit < 0 {
						rbit = 7
						if (int(b[ptsptr]) & (1 << rrbit)) != 0 {
							rlebyte = int(b[rleptr])
							rleptr = rleptr + 1
						}
						rrbit = rrbit - 1
						if rrbit < 0 {
							rrbit = 7
							ptsptr = ptsptr + 1
						}
					}
				}
				lump_offset = lump_offset + 1
			}
			lump_start = lump_start + bytes_per_line * lines
		}
	}

	px := []u8{len: w * h}
	for pl := 0; pl < depth; pl++ {
		bit :: u8(1 << pl)
		for y := 0; y < h; y++ {
			row :: pl * plane_size + y * bytes_per_line
			for i := 0; i < bytes_per_line; i++ {
				v :: int(planes[row + i])
				if v == 0 {
					continue
				}
				for k := 0; k < 8; k++ {
					if (v & (1 << (7 - k))) != 0 {
						x :: i * 8 + k
						px[y * w + x] = px[y * w + x] | bit
					}
				}
			}
		}
	}
	planes.free()
	return Picture{
		w:       w
		h:       h
		depth:   depth
		px:      px
		palette: amiga_palette(b, amos_bank_data + pacpic_palette_at, 1 << depth)
	}
}
