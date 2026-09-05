// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import encoding.binary

// CMap is the font file bytes read through character-to-glyph mapping (`cmap`) table.
alias CMap = []u8

c_windows_encoding_unicode_bmp :: u16(1)
c_windows_encoding_unicode_full :: u16(10)

enum Platform as u16 {
	unicode   = 0
	macintosh = 1
	iso       = 2
	windows   = 3
	custom    = 4
	unknown   = 0xffff // unknown spec id
}

struct CMapTableEntry {
	platform        Platform
	encoding_id     u16 // usage dependent on `platform`
	subtable_offset u32 // offset from start of `cmap`
}

fn (c CMap) table_entry(cmap_offset int, index int) ?CMapTableEntry {
	at :: cmap_offset + 4 + (index * 8)
	if at + 8 > c.len {
		return none
	}
	platform_id :: binary.read_be_u16(c, at)
	return CMapTableEntry{
		platform:        if platform_id <= u16(Platform.custom) { Platform(platform_id) } else { .unknown }
		encoding_id:     binary.read_be_u16(c, at + 2)
		subtable_offset: binary.read_be_u32(c, at + 4)
	}
}

fn (e CMapTableEntry) is_unicode() bool {
	if e.platform == .windows {
		return e.encoding_id == c_windows_encoding_unicode_bmp || e.encoding_id == c_windows_encoding_unicode_full
	}
	return e.platform == .unicode
}

// pick_subtable returns the offset of format 4 or 12 unicode subtable inside the `cmap` table at `cmap_offset`.
fn (c CMap) pick_subtable(cmap_offset int) !int {
	if cmap_offset + 4 > c.len {
		return error('font: truncated cmap table')
	}
	num_subtables :: int(binary.read_be_u16(c, cmap_offset + 2))
	best_subtable := -1
	best_format := -1
	for i := 0; i < num_subtables; i++ {
		entry :: c.table_entry(cmap_offset, i) or { break }
		subtable :: cmap_offset + int(entry.subtable_offset)
		if subtable + 2 > c.len || !entry.is_unicode() {
			continue
		}
		subtable_format :: int(binary.read_be_u16(c, subtable))
		if subtable_format == 12 && best_format < 12 {
			best_subtable = subtable
			best_format = 12
		}
		if subtable_format == 4 && best_format < 4 {
			best_subtable = subtable
			best_format = 4
		}
	}
	if best_subtable < 0 {
		return error('font: no format 4 or 12 unicode cmap subtable')
	}
	return best_subtable
}

// lookup looks up and returns the glyph id for `codepoint` in `subtable`, or `0` (.notdef).
fn (c CMap) lookup(subtable int, codepoint int) int {
	subtable_format :: int(binary.read_be_u16(c, subtable))
	if subtable_format == 4 {
		return c.lookup_format4(subtable, codepoint)
	}
	if subtable_format == 12 {
		return c.lookup_format12(subtable, codepoint)
	}
	return 0
}

fn (c CMap) lookup_format4(subtable int, codepoint int) int {
	if codepoint > 0xffff {
		return 0
	}
	seg_count_x2 :: int(binary.read_be_u16(c, subtable + 6))
	seg_count :: seg_count_x2 / 2
	end_codes :: subtable + 14
	start_codes :: end_codes + seg_count_x2 + 2
	id_deltas :: start_codes + seg_count_x2
	id_range_offsets :: id_deltas + seg_count_x2
	for segment := 0; segment < seg_count; segment++ {
		end_code :: int(binary.read_be_u16(c, end_codes + (segment * 2)))
		if codepoint > end_code {
			continue
		}
		start_code :: int(binary.read_be_u16(c, start_codes + (segment * 2)))
		if codepoint < start_code {
			return 0
		}
		id_delta :: int(binary.read_be_u16(c, id_deltas + (segment * 2)))
		id_range_offset_pos :: id_range_offsets + (segment * 2)
		id_range_offset :: int(binary.read_be_u16(c, id_range_offset_pos))
		if id_range_offset == 0 {
			return (codepoint + id_delta) & 0xffff
		}
		// `id_range_offset` is relative to own position in the subtable
		glyph_id_pos :: id_range_offset_pos + id_range_offset + ((codepoint - start_code) * 2)
		if glyph_id_pos + 2 > c.len {
			return 0
		}
		glyph_id :: int(binary.read_be_u16(c, glyph_id_pos))
		if glyph_id == 0 {
			return 0
		}
		return (glyph_id + id_delta) & 0xffff
	}
	return 0
}

struct MapGroup {
	start_code     u32
	end_code       u32
	start_glyph_id u32
}

fn (c CMap) map_group(subtable int, index int) ?MapGroup {
	at :: subtable + 16 + (index * 12)
	if at + 12 > c.len {
		return none
	}
	return MapGroup{
		start_code:     binary.read_be_u32(c, at)
		end_code:       binary.read_be_u32(c, at + 4)
		start_glyph_id: binary.read_be_u32(c, at + 8)
	}
}

fn (c CMap) lookup_format12(subtable int, codepoint int) int {
	num_groups :: int(binary.read_be_u32(c, subtable + 12))
	for group_index := 0; group_index < num_groups; group_index++ {
		group :: c.map_group(subtable, group_index) or { break }
		start_code :: int(group.start_code)
		if codepoint < start_code {
			return 0
		}
		if codepoint > int(group.end_code) {
			continue
		}
		return int(group.start_glyph_id) + (codepoint - start_code)
	}
	return 0
}
