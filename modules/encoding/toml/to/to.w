// Copyright(C) 2021-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import encoding.toml

// json returns the TOML document `doc` as a JSON encoded string.
pub fn json(doc toml.Doc, a mem.Allocator) string {
	return json_any(doc.root, a)
}

// json_any returns the `toml.Any` `value` as a JSON encoded string.
pub fn json_any(value toml.Any, a mem.Allocator) string {
	sb := strings.new_builder(256, context.temp_allocator)
	write_json(sb, value)
	return sb.clone(__pick_allocator(a, context.@allocator))
}

// json_string returns `s` as a quoted and escaped JSON string.
pub fn json_string(s string, a mem.Allocator) string {
	sb := strings.new_builder(int(s.len) + 2, context.temp_allocator)
	write_json_string(sb, s)
	return sb.clone(__pick_allocator(a, context.@allocator))
}

fn write_json(sb strings.Builder, value toml.Any) {
	match value.kind {
		.null {
			sb.write_string('null')
		}
		.string, .date, .time, .date_time {
			write_json_string(sb, value.text_value)
		}
		.map {
			sb.write_u8(`{`)
			i := 0
			for key, val in value.map_value {
				if i > 0 {
					sb.write_u8(`,`)
				}
				sb.write_u8(` `)
				write_json_string(sb, key)
				sb.write_string(': ')
				write_json(sb, val)
				i++
			}
			sb.write_string(' }')
		}
		.array {
			sb.write_u8(`[`)
			for i, val in value.array_value {
				if i > 0 {
					sb.write_u8(`,`)
				}
				sb.write_u8(` `)
				write_json(sb, val)
			}
			sb.write_string(' ]')
		}
		else {
			sb.write_string(value.to_toml(context.temp_allocator))
		}
	}
}

fn write_json_string(sb strings.Builder, s string) {
	sb.write_u8(`"`)
	for i in 0..int(s.len) {
		ch := s[i]
		match ch {
			`"` {
				sb.write_string('\\"')
			}
			`\\` {
				sb.write_string('\\\\')
			}
			`\n` {
				sb.write_string('\\n')
			}
			`\r` {
				sb.write_string('\\r')
			}
			`\t` {
				sb.write_string('\\t')
			}
			0x08 {
				sb.write_string('\\b')
			}
			0x0c {
				sb.write_string('\\f')
			}
			else {
				if ch < 0x20 || ch == 0x7f {
					sb.write_string('\\u00')
					sb.write_string(ch.hex(context.temp_allocator))
				} else {
					sb.write_u8(ch)
				}
			}
		}
	}
	sb.write_u8(`"`)
}
