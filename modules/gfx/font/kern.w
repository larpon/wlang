// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

// Kerning comes from the `kern` feature of the OpenType `GPOS` table (Pair Adjustment lookups, also inside
// Extension lookups) or, if the font has no such feature, from the format 0 subtables of the `kern` table.
// The XAdvance of the first glyph of a pair is the kerning value. Placement values, the values of the second
// glyph and device tables are not applied. Contextual (`GPOS` lookup type 7 and 8) kerning is not supported.

pub c_font_kerning_run_max :: 8 // max glyphs `KerningRun` looks back to find the left glyph of a pair

// GPOS lookup flags
c_font_lookup_ignore_base_glyphs :: 0x0002
c_font_lookup_ignore_ligatures :: 0x0004
c_font_lookup_ignore_marks :: 0x0008
c_font_lookup_use_mark_filtering_set :: 0x0010
c_font_lookup_ignore_flags :: 0xff1e // all flags that make a lookup skip glyphs

// GDEF glyph classes
c_font_glyph_class_base :: 1
c_font_glyph_class_ligature :: 2
c_font_glyph_class_mark :: 3

c_font_kern_scripts :: ['latn', 'DFLT', 'dflt'] // `GPOS` scripts searched for a `kern` feature, in order

c_font_lookup_pair_adjustment :: 2
c_font_lookup_extension :: 9

// `kern` table coverage bits of version 0 (Microsoft) subtables
c_font_kern_horizontal :: 0x0001
c_font_kern_minimum :: 0x0002
c_font_kern_cross_stream :: 0x0004
c_font_kern_override :: 0x0008

// `kern` table coverage bits of version 1 (Apple) subtables
c_font_apple_kern_vertical :: 0x8000
c_font_apple_kern_cross_stream :: 0x4000
c_font_apple_kern_variation :: 0x2000

enum KerningSource {
	none
	gpos
	kern_table
}

struct KernLookup {
	flags              int
	mark_filtering_set int
	first_subtable     int // index in `Font.kern_pair_subtables`
	subtable_count     int
}

struct KernTableSubtable {
	pairs_offset int
	pair_count   int
	is_override  bool
}

// KerningRun contains the last glyphs of a text for `Font.kerning_units_in_run`.
pub struct KerningRun {
	glyphs [c_font_kerning_run_max]int
	count  int
}

// reset empties `r`, the next glyph starts a new run.
pub fn (r &KerningRun) reset() {
	r.count = 0
}

fn (r &KerningRun) push(glyph_id int) {
	if r.count == c_font_kerning_run_max {
		for i := 1; i < c_font_kerning_run_max; i++ {
			r.glyphs[i - 1] = r.glyphs[i]
		}
		r.count--
	}
	r.glyphs[r.count] = glyph_id
	r.count++
}

// has_kerning returns `true` if `f` has kerning pairs in its `GPOS` or `kern` table.
pub fn (f &Font) has_kerning() bool {
	return match f.kerning_source {
		.none { false }
		.gpos { f.kern_lookups.len > 0 }
		.kern_table { f.kern_table_subtables.len > 0 }
	}
}

// kerning_units returns the kerning between glyphs `left_glyph` and `right_glyph` in font units.
// A negative value moves `right_glyph` closer to `left_glyph`.
pub fn (f &Font) kerning_units(left_glyph int, right_glyph int) int {
	match f.kerning_source {
		.none {
			return 0
		}
		.gpos {
			total := 0
			for lookup in f.kern_lookups {
				if f.is_glyph_ignored(left_glyph, lookup.flags, lookup.mark_filtering_set)
					|| f.is_glyph_ignored(right_glyph, lookup.flags, lookup.mark_filtering_set) {
					continue
				}
				total += f.lookup_pair_x_advance(lookup, left_glyph, right_glyph)
			}
			return total
		}
		.kern_table {
			if f.is_glyph_ignored(left_glyph, c_font_lookup_ignore_marks, 0)
				|| f.is_glyph_ignored(right_glyph, c_font_lookup_ignore_marks, 0) {
				return 0
			}
			return f.kern_table_value(left_glyph, right_glyph)
		}
	}
	panic('(${@code.file}:${@code.line}) unexpected kerning source')
}

// kerning_pixels returns the kerning between `left_codepoint` and `right_codepoint` at `px` pixels.
pub fn (f &Font) kerning_pixels(left_codepoint int, right_codepoint int, px f32) f32 {
	units :: f.kerning_units(f.glyph_index(left_codepoint), f.glyph_index(right_codepoint))
	return f32(units) * f.scale_for_pixels(px)
}

// kerning_units_in_run returns the kerning in font units to add before glyph `glyph_id` and appends it to `run`.
// The left glyph of a pair is the last glyph in `run` that a kerning lookup does not skip, mark glyphs for example.
pub fn (f &Font) kerning_units_in_run(run &KerningRun, glyph_id int) int {
	total := 0
	match f.kerning_source {
		.none {}
		.gpos {
			for lookup in f.kern_lookups {
				if f.is_glyph_ignored(glyph_id, lookup.flags, lookup.mark_filtering_set) {
					continue
				}
				left_glyph :: f.last_glyph_not_ignored(run, lookup.flags, lookup.mark_filtering_set)
				if left_glyph >= 0 {
					total += f.lookup_pair_x_advance(lookup, left_glyph, glyph_id)
				}
			}
		}
		.kern_table {
			if !f.is_glyph_ignored(glyph_id, c_font_lookup_ignore_marks, 0) {
				left_glyph :: f.last_glyph_not_ignored(run, c_font_lookup_ignore_marks, 0)
				if left_glyph >= 0 {
					total = f.kern_table_value(left_glyph, glyph_id)
				}
			}
		}
	}
	run.push(glyph_id)
	return total
}

fn (f &Font) last_glyph_not_ignored(run &KerningRun, flags int, mark_filtering_set int) int {
	for i := run.count - 1; i >= 0; i-- {
		if !f.is_glyph_ignored(run.glyphs[i], flags, mark_filtering_set) {
			return run.glyphs[i]
		}
	}
	return -1
}

// is_glyph_ignored returns `true` if a lookup with `flags` skips glyph `glyph_id` (`GDEF` glyph classes).
fn (f &Font) is_glyph_ignored(glyph_id int, flags int, mark_filtering_set int) bool {
	if (flags & c_font_lookup_ignore_flags) == 0 || f.gdef_glyph_class_def < 0 {
		return false
	}
	glyph_class :: font_class_value(f.data, f.gdef_glyph_class_def, glyph_id)
	if glyph_class == c_font_glyph_class_base {
		return (flags & c_font_lookup_ignore_base_glyphs) != 0
	}
	if glyph_class == c_font_glyph_class_ligature {
		return (flags & c_font_lookup_ignore_ligatures) != 0
	}
	if glyph_class != c_font_glyph_class_mark {
		return false
	}
	if (flags & c_font_lookup_ignore_marks) != 0 {
		return true
	}
	if (flags & c_font_lookup_use_mark_filtering_set) != 0 {
		return !f.is_in_mark_glyph_set(glyph_id, mark_filtering_set)
	}
	mark_attachment_type :: flags >> 8
	if mark_attachment_type != 0 {
		if f.gdef_mark_attach_class_def < 0 {
			return true
		}
		return font_class_value(f.data, f.gdef_mark_attach_class_def, glyph_id) != mark_attachment_type
	}
	return false
}

fn (f &Font) is_in_mark_glyph_set(glyph_id int, set_index int) bool {
	sets :: f.gdef_mark_glyph_sets
	if sets < 0 || font_checked_u16(f.data, sets) != 1 || set_index >= font_checked_u16(f.data, sets + 2) {
		return false
	}
	coverage_offset :: font_checked_u32(f.data, sets + 4 + (set_index * 4))
	if coverage_offset == 0 {
		return false
	}
	return font_coverage_index(f.data, sets + coverage_offset, glyph_id) >= 0
}

// lookup_pair_x_advance returns the XAdvance of the first pair adjustment subtable of `lookup` that matches
// `left_glyph` and `right_glyph`, or `0`.
fn (f &Font) lookup_pair_x_advance(lookup KernLookup, left_glyph int, right_glyph int) int {
	for i := 0; i < lookup.subtable_count; i++ {
		subtable :: f.kern_pair_subtables[lookup.first_subtable + i]
		x_advance :: font_pair_x_advance(f.data, subtable, left_glyph, right_glyph) or { continue }
		return x_advance
	}
	return 0
}

// font_pair_x_advance returns the XAdvance of the first glyph from Pair Adjustment subtable at `subtable`,
// or `none` if the subtable does not match `left_glyph` and `right_glyph`.
fn font_pair_x_advance(data []u8, subtable int, left_glyph int, right_glyph int) ?int {
	coverage_index :: font_coverage_index(data, subtable + font_checked_u16(data, subtable + 2), left_glyph)
	if coverage_index < 0 {
		return none
	}
	subtable_format :: font_checked_u16(data, subtable)
	value_format1 :: font_checked_u16(data, subtable + 4)
	value_format2 :: font_checked_u16(data, subtable + 6)
	value_size1 :: font_value_record_size(value_format1)
	record_size :: value_size1 + font_value_record_size(value_format2)
	if subtable_format == 1 {
		if coverage_index >= font_checked_u16(data, subtable + 8) {
			return none
		}
		pair_set :: subtable + font_checked_u16(data, subtable + 10 + (coverage_index * 2))
		// the PairValueRecords are sorted by second glyph
		pair_record_size :: 2 + record_size
		low := 0
		high := font_checked_u16(data, pair_set) - 1
		for low <= high {
			middle :: (low + high) / 2
			pair_record :: pair_set + 2 + (middle * pair_record_size)
			second_glyph :: font_checked_u16(data, pair_record)
			if second_glyph < right_glyph {
				low = middle + 1
			} else if second_glyph > right_glyph {
				high = middle - 1
			} else {
				return font_value_record_x_advance(data, pair_record + 2, value_format1)
			}
		}
		return none
	}
	if subtable_format == 2 {
		class1 :: font_class_value(data, subtable + font_checked_u16(data, subtable + 8), left_glyph)
		class2 :: font_class_value(data, subtable + font_checked_u16(data, subtable + 10), right_glyph)
		class1_count :: font_checked_u16(data, subtable + 12)
		class2_count :: font_checked_u16(data, subtable + 14)
		if class1 >= class1_count || class2 >= class2_count {
			return none
		}
		class2_record :: subtable + 16 + (((class1 * class2_count) + class2) * record_size)
		return font_value_record_x_advance(data, class2_record, value_format1)
	}
	return none
}

// font_value_record_size returns the byte size of a ValueRecord with `value_format`.
fn font_value_record_size(value_format int) int {
	size := 0
	for bit := 0; bit < 8; bit++ {
		if (value_format & (1 << bit)) != 0 {
			size += 2
		}
	}
	return size
}

// font_value_record_x_advance returns XAdvance of ValueRecord at `record`, or `0` if `value_format` has none.
fn font_value_record_x_advance(data []u8, record int, value_format int) int {
	// XPlacement (bit 0) and YPlacement (bit 1) come before XAdvance (bit 2)
	if (value_format & 4) == 0 {
		return 0
	}
	return font_checked_i16(data, record + font_value_record_size(value_format & 3))
}

// font_coverage_index returns the coverage index of `glyph_id` in Coverage table at `coverage`, or `-1`.
fn font_coverage_index(data []u8, coverage int, glyph_id int) int {
	coverage_format :: font_checked_u16(data, coverage)
	count :: font_checked_u16(data, coverage + 2)
	low := 0
	high := count - 1
	if coverage_format == 1 {
		for low <= high {
			middle :: (low + high) / 2
			covered_glyph :: font_checked_u16(data, coverage + 4 + (middle * 2))
			if covered_glyph < glyph_id {
				low = middle + 1
			} else if covered_glyph > glyph_id {
				high = middle - 1
			} else {
				return middle
			}
		}
		return -1
	}
	if coverage_format == 2 {
		for low <= high {
			middle :: (low + high) / 2
			range_record :: coverage + 4 + (middle * 6)
			if glyph_id < font_checked_u16(data, range_record) {
				high = middle - 1
			} else if glyph_id > font_checked_u16(data, range_record + 2) {
				low = middle + 1
			} else {
				start_glyph :: font_checked_u16(data, range_record)
				return font_checked_u16(data, range_record + 4) + glyph_id - start_glyph
			}
		}
	}
	return -1
}

// font_class_value returns the class of `glyph_id` in Class Definition table at `class_def`, or `0`.
fn font_class_value(data []u8, class_def int, glyph_id int) int {
	class_format :: font_checked_u16(data, class_def)
	if class_format == 1 {
		start_glyph :: font_checked_u16(data, class_def + 2)
		glyph_count :: font_checked_u16(data, class_def + 4)
		if glyph_id < start_glyph || glyph_id >= start_glyph + glyph_count {
			return 0
		}
		return font_checked_u16(data, class_def + 6 + ((glyph_id - start_glyph) * 2))
	}
	if class_format == 2 {
		low := 0
		high := font_checked_u16(data, class_def + 2) - 1
		for low <= high {
			middle :: (low + high) / 2
			range_record :: class_def + 4 + (middle * 6)
			if glyph_id < font_checked_u16(data, range_record) {
				high = middle - 1
			} else if glyph_id > font_checked_u16(data, range_record + 2) {
				low = middle + 1
			} else {
				return font_checked_u16(data, range_record + 4)
			}
		}
	}
	return 0
}

// kern_table_value returns the kerning of `left_glyph` and `right_glyph` in the `kern` table subtables.
fn (f &Font) kern_table_value(left_glyph int, right_glyph int) int {
	total := 0
	for subtable in f.kern_table_subtables {
		// the pairs are sorted by left glyph, then by right glyph
		low := 0
		high := subtable.pair_count - 1
		for low <= high {
			middle :: (low + high) / 2
			pair :: subtable.pairs_offset + (middle * 6)
			pair_left :: font_checked_u16(f.data, pair)
			pair_right :: font_checked_u16(f.data, pair + 2)
			if pair_left < left_glyph || (pair_left == left_glyph && pair_right < right_glyph) {
				low = middle + 1
			} else if pair_left > left_glyph || pair_right > right_glyph {
				high = middle - 1
			} else {
				value :: font_checked_i16(f.data, pair + 4)
				total = if subtable.is_override { value } else { total + value }
				break
			}
		}
	}
	return total
}

// index_kerning indexes the kerning lookups of `GPOS` table at `gpos` and the subtables of `kern` table at `kern`.
// A negative offset is a missing table.
fn (f &Font) index_kerning(gpos int, kern int, a mem.Allocator) {
	f.kern_lookups = []KernLookup{@allocator: a}
	f.kern_pair_subtables = []int{@allocator: a}
	f.kern_table_subtables = []KernTableSubtable{@allocator: a}
	if gpos >= 0 && f.index_gpos_kerning(gpos, a) {
		f.kerning_source = .gpos
		return
	}
	if kern >= 0 {
		f.index_kern_table(kern)
		f.kerning_source = .kern_table
	}
}

// index_gpos_kerning indexes the Pair Adjustment lookups of the `kern` feature of `GPOS` table at `gpos`.
// index_gpos_kerning returns `true` if the font has a `kern` feature.
fn (f &Font) index_gpos_kerning(gpos int, a mem.Allocator) bool {
	major_version :: font_checked_u16(f.data, gpos)
	if major_version != 1 {
		return false
	}
	script_list :: gpos + font_checked_u16(f.data, gpos + 4)
	feature_list :: gpos + font_checked_u16(f.data, gpos + 6)
	lookup_list :: gpos + font_checked_u16(f.data, gpos + 8)
	lookup_indices := []int{@allocator: a}
	defer {
		lookup_indices.free()
	}

	// the default language system of the first script with a `kern` feature
	for script_tag in c_font_kern_scripts {
		lang_sys :: f.default_lang_sys(script_list, pack_font_tag(script_tag))
		if lang_sys >= 0 && f.collect_kern_lookups(lang_sys, feature_list, &lookup_indices) {
			break
		}
	}
	if lookup_indices.len == 0 {
		return false
	}
	// lookups apply in LookupList order, a lookup of more than one `kern` feature applies once
	for i := 1; i < lookup_indices.len; i++ {
		lookup_index :: lookup_indices[i]
		j := i - 1
		for j >= 0 && lookup_indices[j] > lookup_index {
			lookup_indices[j + 1] = lookup_indices[j]
			j--
		}
		lookup_indices[j + 1] = lookup_index
	}
	lookup_count :: font_checked_u16(f.data, lookup_list)
	for i := 0; i < lookup_indices.len; i++ {
		if (i > 0 && lookup_indices[i] == lookup_indices[i - 1]) || lookup_indices[i] >= lookup_count {
			continue
		}
		f.index_kern_lookup(lookup_list + font_checked_u16(f.data, lookup_list + 2 + (lookup_indices[i] * 2)))
	}
	return true
}

// default_lang_sys returns the offset of the default LangSys table of script `script_tag`, or `-1`.
fn (f &Font) default_lang_sys(script_list int, script_tag u32) int {
	script_count :: font_checked_u16(f.data, script_list)
	for i := 0; i < script_count; i++ {
		script_record :: script_list + 2 + (i * 6)
		if u32(font_checked_u32(f.data, script_record)) != script_tag {
			continue
		}
		script :: script_list + font_checked_u16(f.data, script_record + 4)
		default_lang_sys_offset :: font_checked_u16(f.data, script)
		if default_lang_sys_offset == 0 {
			return -1
		}
		return script + default_lang_sys_offset
	}
	return -1
}

// collect_kern_lookups appends the lookup indices of all `kern` features of LangSys table at `lang_sys` to
// `lookup_indices`, and returns `true` if `lang_sys` has a `kern` feature.
fn (f &Font) collect_kern_lookups(lang_sys int, feature_list int, lookup_indices &[]int) bool {
	kern_tag :: pack_font_tag('kern')
	feature_count :: font_checked_u16(f.data, feature_list)
	required_feature :: font_checked_u16(f.data, lang_sys + 2)
	lang_sys_feature_count :: font_checked_u16(f.data, lang_sys + 4)
	has_kern_feature := false
	// index `-1` is the required feature
	for i := -1; i < lang_sys_feature_count; i++ {
		feature_index :: if i < 0 { required_feature } else { font_checked_u16(f.data, lang_sys + 6 + (i * 2)) }
		if feature_index >= feature_count {
			continue
		}
		feature_record :: feature_list + 2 + (feature_index * 6)
		if u32(font_checked_u32(f.data, feature_record)) != kern_tag {
			continue
		}
		has_kern_feature = true
		feature :: feature_list + font_checked_u16(f.data, feature_record + 4)
		lookup_index_count :: font_checked_u16(f.data, feature + 2)
		for j := 0; j < lookup_index_count; j++ {
			*lookup_indices << font_checked_u16(f.data, feature + 4 + (j * 2))
		}
	}
	return has_kern_feature
}

// index_kern_lookup appends Lookup table at `lookup` to `f.kern_lookups` if it has Pair Adjustment subtables.
fn (f &Font) index_kern_lookup(lookup int) {
	lookup_type :: font_checked_u16(f.data, lookup)
	flags :: font_checked_u16(f.data, lookup + 2)
	subtable_count :: font_checked_u16(f.data, lookup + 4)
	first_subtable :: f.kern_pair_subtables.len
	for i := 0; i < subtable_count; i++ {
		subtable := lookup + font_checked_u16(f.data, lookup + 6 + (i * 2))
		subtable_type := lookup_type
		if lookup_type == c_font_lookup_extension && font_checked_u16(f.data, subtable) == 1 {
			subtable_type = font_checked_u16(f.data, subtable + 2)
			subtable += font_checked_u32(f.data, subtable + 4)
		}
		subtable_format :: font_checked_u16(f.data, subtable)
		if subtable_type == c_font_lookup_pair_adjustment && (subtable_format == 1 || subtable_format == 2) {
			f.kern_pair_subtables << subtable
		}
	}
	if f.kern_pair_subtables.len == first_subtable {
		return
	}
	f.kern_lookups << KernLookup{
		flags:              flags
		mark_filtering_set: if (flags & c_font_lookup_use_mark_filtering_set) != 0 {
			font_checked_u16(f.data, lookup + 6 + (subtable_count * 2))
		} else {
			0
		}
		first_subtable:     first_subtable
		subtable_count:     f.kern_pair_subtables.len - first_subtable
	}
}

// index_kern_table indexes the horizontal format 0 subtables of version 0 or 1 `kern` table at `kern`.
// Cross-stream, minimum, variation and vertical subtables are skipped.
fn (f &Font) index_kern_table(kern int) {
	is_apple :: font_checked_u32(f.data, kern) == 0x00010000
	if !is_apple && font_checked_u16(f.data, kern) != 0 {
		return
	}
	subtable_count :: if is_apple { font_checked_u32(f.data, kern + 4) } else { font_checked_u16(f.data, kern + 2) }
	subtable := if is_apple { kern + 8 } else { kern + 4 }
	for i := 0; i < subtable_count && subtable < int(f.data.len); i++ {
		// a version 0 subtable header is version, length and coverage `u16`s
		// a version 1 subtable header is length `u32`, coverage and tuple index `u16`s
		length :: if is_apple { font_checked_u32(f.data, subtable) } else { font_checked_u16(f.data, subtable + 2) }
		coverage :: font_checked_u16(f.data, subtable + 4)
		subtable_format :: if is_apple { coverage & 0xff } else { coverage >> 8 }
		is_used :: if is_apple {
			(coverage & (c_font_apple_kern_vertical | c_font_apple_kern_cross_stream | c_font_apple_kern_variation)) == 0
		} else {
			(coverage & (c_font_kern_horizontal | c_font_kern_minimum | c_font_kern_cross_stream)) == c_font_kern_horizontal
		}
		header_size :: if is_apple { 8 } else { 6 }
		if subtable_format == 0 && is_used {
			// format 0 has pair count, search range, entry selector and range shift `u16`s, then the pairs
			pairs_offset :: subtable + header_size + 8
			available_pairs :: (f.data.len - pairs_offset) / 6
			pair_count :: font_checked_u16(f.data, subtable + header_size)
			f.kern_table_subtables << KernTableSubtable{
				pairs_offset: pairs_offset
				pair_count:   if pair_count > available_pairs { available_pairs } else { pair_count }
				is_override:  !is_apple && (coverage & c_font_kern_override) != 0
			}
		}
		if length <= 0 {
			break
		}
		subtable += length
	}
}

// index_gdef saves the offsets of glyph class, mark attachment class and mark glyph set tables of `GDEF` at `gdef`.
fn (f &Font) index_gdef(gdef int) {
	if font_checked_u16(f.data, gdef) != 1 {
		return
	}
	glyph_class_def :: font_checked_u16(f.data, gdef + 4)
	if glyph_class_def != 0 {
		f.gdef_glyph_class_def = gdef + glyph_class_def
	}
	mark_attach_class_def :: font_checked_u16(f.data, gdef + 10)
	if mark_attach_class_def != 0 {
		f.gdef_mark_attach_class_def = gdef + mark_attach_class_def
	}
	// version 1.2 and later
	if font_checked_u16(f.data, gdef + 2) >= 2 {
		mark_glyph_sets :: font_checked_u16(f.data, gdef + 12)
		if mark_glyph_sets != 0 {
			f.gdef_mark_glyph_sets = gdef + mark_glyph_sets
		}
	}
}

// font_checked_u16 returns the big endian `u16` at `offset`, or `0` if it is outside `bytes`.
fn font_checked_u16(bytes []u8, offset int) int {
	if offset < 0 || offset + 2 > bytes.len {
		return 0
	}
	return (int(bytes[offset]) << 8) | int(bytes[offset + 1])
}

// font_checked_i16 returns the big endian `i16` at `offset`, or `0` if it is outside `bytes`.
fn font_checked_i16(bytes []u8, offset int) int {
	value :: font_checked_u16(bytes, offset)
	return if value >= 32768 { value - 65536 } else { value }
}

// font_checked_u32 returns the big endian `u32` at `offset` as `int`, or `0` if it is outside `bytes`.
fn font_checked_u32(bytes []u8, offset int) int {
	if offset < 0 || offset + 4 > bytes.len {
		return 0
	}
	return int((u32(bytes[offset]) << u32(24)) | (u32(bytes[offset + 1]) << u32(16)) | (u32(bytes[offset + 2]) << u32(8)) | u32(bytes[offset + 3]))
}
