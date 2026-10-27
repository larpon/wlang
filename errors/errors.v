// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module errors

import os
import w
import w.util
import w.facts as _ { Facts }

pub fn pretty(facts &Facts, werr w.WError) string {
	assert facts != unsafe { nil }
	// dump(facts)
	mut text := ''
	pos := werr.pos
	if input := facts.get_input(pos.input_id) {
		// dump(input)
		text = match input.type {
			.code {
				'<memory>:${pos.line}:${pos.col}: error: ${werr.text}\n' +
					make_excerpt(input.source.bytes(), pos)
			}
			.file {
				// TODO: OPTIMIZE: do not be a pig and load the file everytime .... this should be cached somehow, probably in `Facts`
				bytes := os.read_bytes(input.source) or {
					panic('pretty failed reading file "${input.source}"')
				}
				'${os.file_name(input.source)}:${pos.line}:${pos.col}: error: ${werr.text}\n' +
					make_excerpt(bytes, pos)
			}
			.buffer_u8 {
				'<memory>:${pos.line}:${pos.col}: error: ${werr.text}\n' +
					make_excerpt(input.buffer_u8, pos)
			}
		}
	} else {
		text = '<memory>:${pos.line}:${pos.col}: error: ${werr.text}'
	}

	if werr.details.text != '' {
		text += '\ndetails:\n${werr.details.text}'
	}
	// dump(werr)
	// dump(input)

	return text
}

const c_render_tab_as = '  '

fn make_excerpt(source []u8, pos w.Pos) string {
	if source.len > 0 {
		index := if pos.index >= source.len { source.len - 1 } else { pos.index }
		// TODO: yuk-sauce, does not work with unicode but good enough for now
		// NOTE: pos.index == start of token
		mut index_of_eol_above := util.index(source, `\n`, index, -1) + 1
		if index_of_eol_above < 0 {
			index_of_eol_above = 0
		}
		index_of_start_above := util.index(source, `\n`, index_of_eol_above - 1, -1) + 1
		excerpt_before := source#[index_of_start_above..index_of_eol_above].clone()

		mut index_of_eol := util.index(source, `\n`, index, 1)
		if index_of_eol < 0 {
			index_of_eol = source.len
		}
		excerpt_mid := source#[index_of_eol_above..index_of_eol].clone()

		mut index_of_eol_below := util.index(source, `\n`, index_of_eol, 1)
		excerpt_after := source#[index_of_eol..index_of_eol_below].clone()
		mut excerpt := ''
		if excerpt_before.len > 0 {
			excerpt += excerpt_before.bytestr()
		}
		if excerpt_mid.len > 0 {
			mid := excerpt_mid.bytestr()
			excerpt += mid //.replace('')
			mut pad := ''
			for i := index_of_eol_above; i < index; i++ {
				pad += if source[i] == `\t` { c_render_tab_as } else { ' ' }
			}
			underline_len := if index + pos.len > index_of_eol {
				index_of_eol - index
			} else {
				pos.len
			}
			excerpt_underline := pad + '~'.repeat(underline_len)
			excerpt += '\n' + excerpt_underline
		}
		if excerpt_after.len > 0 {
			excerpt += excerpt_after.bytestr()
		}
		return excerpt.replace('\t', c_render_tab_as)
	}
	return ''
}
