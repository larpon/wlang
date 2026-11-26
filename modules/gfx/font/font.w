// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `gfx.font` is a pure W font engine. It parses TrueType (`.ttf`) files, read glyph data and kerning and rasterizes it
// as antialiased 8-bit data maps.
//
// ```w
// $import gfx.font
//
// f := font.load_from_file('DejaVuSans.ttf', context.@allocator) or { panic(err.msg()) }
// g := f.rasterize(`A`, 32.0, context.@allocator) or { panic(err.msg()) }
// ```
$import mem
$import os
$import encoding.binary

// Font is a parsed TrueType font
pub struct Font {
	data                       []u8
	is_data_owned              bool
	allocator                  mem.Allocator
	units_per_em               int
	num_glyphs                 int
	glyph_offset_format        GlyphOffsetFormat
	loca_offset                int
	glyf_offset                int
	head_offset                int
	hhea_offset                int
	hmtx_offset                int
	cmap_subtable_offset       int
	num_hmetrics               int
	ascent                     int
	descent                    int
	line_gap                   int
	kerning_source             KerningSource
	kern_lookups               []KernLookup
	kern_pair_subtables        []int // Pair Adjustment subtable offsets of `kern_lookups`
	kern_table_subtables       []KernTableSubtable
	gdef_glyph_class_def       int
	gdef_mark_attach_class_def int
	gdef_mark_glyph_sets       int
}

// Glyph is a rasterized glyph
pub struct Glyph {
	w         int
	h         int
	alpha     []u8 // `w * h` alpha values, 0 (transparent) 255 (opaque)
	left      int // x offset from "pen" to bitmap's left edge
	top       int // y offset from baseline UP to bitmap's top edge
	advance   f32 // horizontal "pen" advance in pixels
	allocator mem.Allocator
}

pub fn (g &Glyph) free() {
	g.alpha.free()
}

// load_from_file parses the TrueType file at `path`.
pub fn load_from_file(path string, a mem.Allocator) !&Font {
	data := os.read_bytes(path, a) or { return error('font: can not read "${path}": ${err.msg()}'@error) }
	loaded_font := load_from_bytes(data, a) or {
		data.free()
		return err
	}
	loaded_font.is_data_owned = true
	return loaded_font
}

struct TableEntry {
	tag    u32
	offset u32
}

fn table_entry(data []u8, index int) ?TableEntry {
	at :: 12 + (index * 16)
	if at + 16 > data.len {
		return none
	}
	return TableEntry{
		tag:    binary.read_be_u32(data, at)
		offset: binary.read_be_u32(data, at + 8)
	}
}

enum GlyphOffsetFormat as u16 {
	short = 0 // `u16` offsets divided by 2
	long  = 1 // `u32` offsets
}

struct FontHeader {
	units_per_em        u16
	glyph_offset_format GlyphOffsetFormat
}

fn read_font_header(data []u8, offset int) !FontHeader {
	if offset < 0 || offset + 54 > data.len {
		return error('font: truncated `head` table')
	}
	glyph_offset_format :: binary.read_be_u16(data, offset + 50)
	if glyph_offset_format > u16(GlyphOffsetFormat.long) {
		return error('font: unknown glyph offset format ${glyph_offset_format}'@error)
	}
	return FontHeader{
		units_per_em:        binary.read_be_u16(data, offset + 18)
		glyph_offset_format: GlyphOffsetFormat(glyph_offset_format)
	}
}

struct MaxProfile {
	num_glyphs u16
}

fn read_max_profile(data []u8, offset int) !MaxProfile {
	if offset < 0 || offset + 6 > data.len {
		return error('font: truncated `maxp` table')
	}
	return MaxProfile{
		num_glyphs: binary.read_be_u16(data, offset + 4)
	}
}

// HorizontalHeader (`hhea` table)
struct HorizontalHeader {
	ascent       int
	descent      int
	line_gap     int
	num_hmetrics u16 // horizontal metrics in the `hmtx` table
}

fn read_horizontal_header(data []u8, offset int) !HorizontalHeader {
	if offset < 0 || offset + 36 > data.len {
		return error('font: truncated `hhea` table')
	}
	return HorizontalHeader{
		ascent:       font_i16(data, offset + 4)
		descent:      font_i16(data, offset + 6)
		line_gap:     font_i16(data, offset + 8)
		num_hmetrics: binary.read_be_u16(data, offset + 34)
	}
}

// load_from_bytes loads and parses TrueType face from `data`.
// NOTE: caller of load_from_bytes should own `data` bytes and `data` must outlive `Font`.
pub fn load_from_bytes(data []u8, a mem.Allocator) !&Font {
	alloc :: __pick_allocator(a, context.@allocator)
	if data.len < 12 {
		return error('font: the data is too small to be a TrueType file'@error)
	}
	sfnt_version :: binary.read_be_u32(data, 0)
	// 0x00010000 is TrueType outlines, 'true' (0x74727565) is Apple TrueType
	if sfnt_version != u32(0x00010000) && sfnt_version != u32(0x74727565) {
		return error('font: not a TrueType file (unsupported sfnt tag)'@error)
	}
	num_tables :: int(binary.read_be_u16(data, 4))
	parsed_font := &Font{
		data:                       data
		allocator:                  alloc
		loca_offset:                -1
		glyf_offset:                -1
		head_offset:                -1
		hhea_offset:                -1
		hmtx_offset:                -1
		gdef_glyph_class_def:       -1
		gdef_mark_attach_class_def: -1
		gdef_mark_glyph_sets:       -1
		@allocator:                 alloc
	}
	maxp_offset := -1
	cmap_offset := -1
	gpos_offset := -1
	gdef_offset := -1
	kern_offset := -1
	for table_index := 0; table_index < num_tables; table_index++ {
		table :: table_entry(data, table_index) or { break }
		table_tag :: table.tag
		table_offset :: int(table.offset)
		if table_tag == pack_font_tag('head') {
			parsed_font.head_offset = table_offset
		}
		if table_tag == pack_font_tag('maxp') {
			maxp_offset = table_offset
		}
		if table_tag == pack_font_tag('hhea') {
			parsed_font.hhea_offset = table_offset
		}
		if table_tag == pack_font_tag('hmtx') {
			parsed_font.hmtx_offset = table_offset
		}
		if table_tag == pack_font_tag('loca') {
			parsed_font.loca_offset = table_offset
		}
		if table_tag == pack_font_tag('glyf') {
			parsed_font.glyf_offset = table_offset
		}
		if table_tag == pack_font_tag('cmap') {
			cmap_offset = table_offset
		}
		if table_tag == pack_font_tag('GPOS') {
			gpos_offset = table_offset
		}
		if table_tag == pack_font_tag('GDEF') {
			gdef_offset = table_offset
		}
		if table_tag == pack_font_tag('kern') {
			kern_offset = table_offset
		}
	}
	if parsed_font.head_offset < 0 || maxp_offset < 0 || parsed_font.loca_offset < 0 || parsed_font.glyf_offset < 0
		|| cmap_offset < 0 {
		parsed_font.free()
		return error('font: the file is missing a required table (head/maxp/loca/glyf/cmap)'@error)
	}
	font_header :: read_font_header(data, parsed_font.head_offset) or {
		parsed_font.free()
		return err
	}
	parsed_font.units_per_em = int(font_header.units_per_em)
	if parsed_font.units_per_em == 0 {
		parsed_font.units_per_em = 1000
	}
	parsed_font.glyph_offset_format = font_header.glyph_offset_format
	max_profile :: read_max_profile(data, maxp_offset) or {
		parsed_font.free()
		return err
	}
	parsed_font.num_glyphs = int(max_profile.num_glyphs)
	if parsed_font.hhea_offset >= 0 {
		horizontal_header :: read_horizontal_header(data, parsed_font.hhea_offset) or {
			parsed_font.free()
			return err
		}
		parsed_font.ascent = horizontal_header.ascent
		parsed_font.descent = horizontal_header.descent
		parsed_font.line_gap = horizontal_header.line_gap
		parsed_font.num_hmetrics = int(horizontal_header.num_hmetrics)
	}
	cmap :CMap: data
	parsed_font.cmap_subtable_offset = cmap.pick_subtable(cmap_offset) or {
		parsed_font.free()
		return error('font: no usable unicode cmap subtable (need format 4 or 12)'@error)
	}
	if gdef_offset >= 0 {
		parsed_font.index_gdef(gdef_offset)
	}
	parsed_font.index_kerning(gpos_offset, kern_offset, alloc)
	return parsed_font
}

// free releases `f` (and internal data bytes).
pub fn (f &Font) free() {
	if f.is_data_owned {
		f.data.free()
	}
	f.kern_lookups.free()
	f.kern_pair_subtables.free()
	f.kern_table_subtables.free()
	f.allocator.free(f)
}

// scale_for_pixels returns the units to pixels factor for a `px` pixel em size.
pub fn (f &Font) scale_for_pixels(px f32) f32 {
	return px / f32(f.units_per_em)
}

// line_height returns the recommended baseline-to-baseline distance at `px` pixels.
pub fn (f &Font) line_height(px f32) f32 {
	return f32(f.ascent - f.descent + f.line_gap) * f.scale_for_pixels(px)
}

// ascent_pixels returns the baseline-to-top ascent at `px` pixels.
pub fn (f &Font) ascent_pixels(px f32) f32 {
	return f32(f.ascent) * f.scale_for_pixels(px)
}

// descent_pixels returns the baseline-to-bottom descent at `px` pixels, a negative value below the baseline.
pub fn (f &Font) descent_pixels(px f32) f32 {
	return f32(f.descent) * f.scale_for_pixels(px)
}

// line_gap_pixels returns the extra space between lines at `px` pixels.
pub fn (f &Font) line_gap_pixels(px f32) f32 {
	return f32(f.line_gap) * f.scale_for_pixels(px)
}

// glyph_index returns the glyph id for unicode `codepoint`, or `0` (.notdef).
pub fn (f &Font) glyph_index(codepoint int) int {
	cmap :CMap: f.data
	return cmap.lookup(f.cmap_subtable_offset, codepoint)
}

// advance_pixels returns the horizontal advance of `codepoint` at `px` pixels.
pub fn (f &Font) advance_pixels(codepoint int, px f32) f32 {
	glyph_id :: f.glyph_index(codepoint)
	return f32(f.glyph_advance_units(glyph_id)) * f.scale_for_pixels(px)
}

// glyph_advance_units returns the horizontal advance of glyph `glyph_id` in font units.
pub fn (f &Font) glyph_advance_units(glyph_id int) int {
	if f.hmtx_offset < 0 || f.num_hmetrics == 0 {
		return f.units_per_em / 2
	}
	// glyphs past `num_hmetrics` shares advance from prev metric
	metric_index :: if glyph_id < f.num_hmetrics { glyph_id } else { f.num_hmetrics - 1 }
	return int(binary.read_be_u16(f.data, f.hmtx_offset + (metric_index * 4)))
}

// pack_font_tag packs a 4 character table tag into a big endian `u32`.
fn pack_font_tag(tag string) u32 {
	return (u32(tag[0]) << u32(24)) | (u32(tag[1]) << u32(16)) | (u32(tag[2]) << u32(8)) | u32(tag[3])
}

// font_i16 returns the signed big endian 16-bit integer at `offset`.
fn font_i16(bytes []u8, offset int) int {
	value :: int(binary.read_be_u16(bytes, offset))
	if value >= 32768 {
		return value - 65536
	}
	return value
}

$load './cmap.w'
$load './outline.w'
$load './raster.w'
$load './draw.w'
$load './kern.w'
