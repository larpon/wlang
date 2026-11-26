// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import term
$import term.message
$import w
$import w.util
$import w.facts

// pretty returns `werr` as `file:line:col: error: text`, the source lines around it and its details.
pub fn pretty(f &facts.Facts, werr w.WError, is_colored bool, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	assert f != nil
	text := ''
	pos := werr.pos
	ta :: context.temp_allocator
	error_label :: message.label(.error, is_colored, ta)
	if input := f.get_input(pos.input_id) {
		if input.type == .code {
			bytes := input.source.bytes(alloc)
			excerpt := make_excerpt(bytes, pos, is_colored, alloc)
			text = '${location('<memory>', pos, is_colored)} ${error_label} ${werr.text}\n${excerpt}'@(alloc)
			free_str(excerpt, alloc)
			bytes.free()
		} else if input.type == .file {
			// TODO: OPTIMIZE: do not be a pig and load the file everytime .... this should be cached somehow, probably in `Facts`
			bytes := os.read_bytes(input.source, alloc) or {
				panic('pretty failed reading file "${input.source}"')
			}
			name := os.file_name(input.source, alloc)
			excerpt := make_excerpt(bytes, pos, is_colored, alloc)
			text = '${location(name, pos, is_colored)} ${error_label} ${werr.text}\n${excerpt}'@(alloc)
			free_str(excerpt, alloc)
			free_str(name, alloc)
			bytes.free()
		} else {
			excerpt := make_excerpt(input.buffer_u8, pos, is_colored, alloc)
			text = '${location('<memory>', pos, is_colored)} ${error_label} ${werr.text}\n${excerpt}'@(alloc)
			free_str(excerpt, alloc)
		}
	} else {
		text = '${location('<memory>', pos, is_colored)} ${error_label} ${werr.text}'@(alloc)
	}

	if werr.details.text != '' {
		with_details :: '${text}\n${message.label(.details, is_colored, ta)}\n${werr.details.text}'@(alloc)
		free_str(text, alloc)
		text = with_details
	}
	return text
}

c_render_tab_as :: '  '

fn location(name string, pos w.Pos, is_colored bool) string {
	text :: '${name}:${pos.line}:${pos.col}:'@temp
	return if is_colored { term.bold(text, context.temp_allocator) } else { text }
}

// free_str frees `s` if `a` allocated it (an empty string is a literal).
fn free_str(s string, a mem.Allocator) {
	if s.len > 0 {
		a.free(s.str)
	}
}

// clamped_str returns `source[start..end]` as a string, the bounds clamped into `source` (V's `#[..]`).
fn clamped_str(source []u8, start int, end int, a mem.Allocator) string {
	s := if start < 0 { 0 } else if start > source.len { source.len } else { start }
	e :: if end < 0 { 0 } else if end > source.len { source.len } else { end }
	if e <= s {
		return ''
	}
	return string{str: &u8(source.data) + s, len: u32(e - s)}.clone(a)
}

fn make_excerpt(source []u8, pos w.Pos, is_colored bool, a mem.Allocator) string {
	if source.len > 0 {
		index := if pos.index >= source.len { source.len - 1 } else { pos.index }
		// TODO: yuk-sauce, does not work with unicode but good enough for now
		// NOTE: pos.index == start of token
		index_of_eol_above := util.index(source, `\n`, index, -1) + 1
		if index_of_eol_above < 0 {
			index_of_eol_above = 0
		}
		index_of_start_above := util.index(source, `\n`, index_of_eol_above - 1, -1) + 1
		excerpt_before := clamped_str(source, index_of_start_above, index_of_eol_above, a)

		index_of_eol := util.index(source, `\n`, index, 1)
		if index_of_eol < 0 {
			index_of_eol = source.len
		}
		excerpt_mid := clamped_str(source, index_of_eol_above, index_of_eol, a)

		index_of_eol_below := util.index(source, `\n`, index_of_eol, 1)
		excerpt_after := clamped_str(source, index_of_eol, index_of_eol_below, a)
		excerpt := ''
		if excerpt_before.len > 0 {
			excerpt = excerpt_before.clone(a)
		}
		if excerpt_mid.len > 0 {
			pad := ''
			for i := index_of_eol_above; i < index; i++ {
				grown := if source[i] == `\t` { '${pad}${c_render_tab_as}'@(a) } else { '${pad} '@(a) }
				free_str(pad, a)
				pad = grown
			}
			underline_len := if index + int(pos.len) > index_of_eol { index_of_eol - index } else { int(pos.len) }
			tildes := message.color(.error, '~'.repeat(underline_len, context.temp_allocator), is_colored, a)
			grown := '${excerpt}${excerpt_mid}\n${pad}${tildes}'@(a)
			free_str(excerpt, a)
			excerpt = grown
			free_str(tildes, a)
			free_str(pad, a)
		}
		if excerpt_after.len > 0 {
			grown :: '${excerpt}${excerpt_after}'@(a)
			free_str(excerpt, a)
			excerpt = grown
		}
		free_str(excerpt_before, a)
		free_str(excerpt_mid, a)
		free_str(excerpt_after, a)
		out :: excerpt.replace('\t', c_render_tab_as, a)
		free_str(excerpt, a)
		return out
	}
	return ''
}
