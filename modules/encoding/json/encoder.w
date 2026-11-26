// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

c_hex_digits :: '0123456789abcdef' // digits of `\u00XX` escapes
c_string_block :: 4096 // bytes of string escape operation

// Encoder encodes W values as JSON text.
struct Encoder {
	sb        strings.Builder
	allocator mem.Allocator
	pretty    bool
	level     int
}

fn make_encoder(a mem.Allocator, pretty bool) Encoder {
	alloc := __pick_allocator(a, context.@allocator)
	return Encoder{
		sb:        strings.new_builder(256, alloc)
		allocator: alloc
		pretty:    pretty
	}
}

// text returns the encoded text in the memory of the encoder.
fn (e &Encoder) text() string {
	n := e.sb.len
	e.sb.write_byte(0)
	// the unused capacity is given back without copying the text
	data := e.allocator.resize(e.sb.data, u64(e.sb.cap), u64(n + 1))
	return string{
		str: data
		len: u32(n)
	}
}

// write_newline starts a new line indented for the current level if the output is pretty.
@[inline]
fn (e &Encoder) write_newline() {
	if e.pretty {
		e.sb.write_byte(`\n`)
		for _ in 0..e.level {
			e.sb.write_string('  ')
		}
	}
}

// open_container writes `open` and starts a new level.
@[inline]
fn (e &Encoder) open_container(open u8) {
	e.sb.write_byte(open)
	e.level++
}

// close_container ends the current level and writes `close`.
@[inline]
fn (e &Encoder) close_container(close u8, is_empty bool) {
	e.level--
	if !is_empty {
		e.write_newline()
	}
	e.sb.write_byte(close)
}

// write_key writes the object key `key` + `:`.
@[inline]
fn (e &Encoder) write_key(key string, is_first bool) {
	if !is_first {
		e.sb.write_byte(`,`)
	}
	e.write_newline()
	e.write_string(key)
	if e.pretty {
		e.sb.write_string(': ')
	} else {
		e.sb.write_byte(`:`)
	}
}

fn (e &Encoder) write_map_key(key $K, is_first bool) {
	$if $typeof(K).kind == TypeInfoKind.string {
		e.write_key(key, is_first)
	} $else {
		e.write_key('${key}'@temp, is_first)
	}
}

// write_string writes `s` as a quoted and escaped JSON string.
// NOTE: Invalid UTF-8 outputs as `\ufffd`
fn (e &Encoder) write_string(s string) {
	n := int(s.len)
	src := s.str
	i := 0
	e.sb.write_byte(`"`)
	for i < n {
		block_end := if n - i > c_string_block { i + c_string_block } else { n }
		e.sb.ensure_cap(e.sb.len + (block_end - i) * 6 + 8)
		out := &u8(e.sb.data)
		j := e.sb.len
		for i < block_end {
			c := src[i]
			if c >= 0x20 && c != `"` && c != `\\` && c < 0x80 {
				out[j] = c
				j++
				i++
				continue
			}
			if c >= 0x80 {
				len := utf8_sequence_len(src, i, n)
				if len > 0 {
					for _ in 0..len {
						out[j] = src[i]
						j++
						i++
					}
					continue
				}
			}
			out[j] = `\\`
			match c {
				`"`, `\\` {
					out[j + 1] = c
					j += 2
				}
				`\n` {
					out[j + 1] = `n`
					j += 2
				}
				`\r` {
					out[j + 1] = `r`
					j += 2
				}
				`\t` {
					out[j + 1] = `t`
					j += 2
				}
				0x08 {
					out[j + 1] = `b`
					j += 2
				}
				0x0C {
					out[j + 1] = `f`
					j += 2
				}
				else {
					// a `\u00XX` escape, or `\ufffd` for invalid UTF-8
					out[j + 1] = `u`
					if c >= 0x80 {
						out[j + 2] = `f`
						out[j + 3] = `f`
						out[j + 4] = `f`
						out[j + 5] = `d`
					} else {
						out[j + 2] = `0`
						out[j + 3] = `0`
						out[j + 4] = c_hex_digits.str[c >> 4]
						out[j + 5] = c_hex_digits.str[c & 15]
					}
					j += 6
				}
			}
			i++
		}
		e.sb.len = j
	}
	e.sb.write_byte(`"`)
}

// write_u64 writes the decimal `n`.
fn (e &Encoder) write_u64(n u64) {
	digits := [20]u8{}
	i := 20
	rest := n
	for {
		i--
		digits[i] = u8(`0`) + u8(rest % 10)
		rest = rest / 10
		if rest == 0 {
			break
		}
	}
	e.sb.write_ptr(&digits[i], 20 - i)
}

// write_f64 writes `f`, or `null` if it is NaN or infinite.
fn (e &Encoder) write_f64(f f64, is_f32 bool) {
	if f != f || f - f != 0 {
		e.sb.write_string('null')
		return
	}
	// exact integers are written without a fraction
	if f >= -9007199254740992.0 && f <= 9007199254740992.0 && f != 0 && f64(i64(f)) == f {
		e.sb.write_i64(i64(f))
		return
	}
	text := if is_f32 { f32(f).str(context.@allocator) } else { f.str(context.@allocator) }
	e.sb.write_string(text)
	context.@allocator.free(text.str)
}

// write_any writes the `Any` `value`.
fn (e &Encoder) write_any(value &Any) {
	match value.kind {
		.null {
			e.sb.write_string('null')
		}
		.bool {
			e.sb.write_string(if value.bool_value { 'true' } else { 'false' })
		}
		.number {
			e.sb.write_string(if value.text_value.len > 0 { value.text_value } else { '0' })
		}
		.string {
			e.write_string(value.text_value)
		}
		.array {
			e.open_container(`[`)
			for i in 0..value.items.len {
				if i > 0 {
					e.sb.write_byte(`,`)
				}
				e.write_newline()
				e.write_any(&value.items[i])
			}
			e.close_container(`]`, value.items.len == 0)
		}
		.map {
			e.open_container(`{`)
			for i in 0..value.items.len {
				e.write_key(value.items[i].key, i == 0)
				e.write_any(&value.items[i])
			}
			e.close_container(`}`, value.items.len == 0)
		}
	}
}

// encode_value writes `value`.
fn (e &Encoder) encode_value(value $T) {
	$if $typeof(T).name == $typeof(Any).name {
		e.write_any(&value)
	} $else $if $typeof(T).kind == TypeInfoKind.string {
		e.write_string(value)
	} $else $if $typeof(T).name == 'bool' {
		e.sb.write_string(if value { 'true' } else { 'false' })
	} $else $if $typeof(T).name == 'f64' {
		e.write_f64(value, false)
	} $else $if $typeof(T).name == 'f32' {
		e.write_f64(f64(value), true)
	} $else $if $typeof(T).kind == TypeInfoKind.primitive {
		$if $typeof(T).is_signed {
			e.sb.write_i64(i64(value))
		} $else {
			e.write_u64(u64(value))
		}
	} $else $if $typeof(T).kind == TypeInfoKind.rune {
		text := [4]u8{}
		e.write_string(utf8_rune_text(value, &text[0]))
	} $else $if $typeof(T).kind == TypeInfoKind.enum {
		$for variant in $typeof(T).variants {
			if i64(value) == variant.value {
				e.write_string(variant.name)
				return
			}
		}
		e.sb.write_i64(i64(value))
	} $else $if $typeof(T).kind == TypeInfoKind.pointer {
		if value == nil {
			e.sb.write_string('null')
		} else {
			e.encode_value(*value)
		}
	} $else $if $typeof(T).kind == TypeInfoKind.array {
		e.open_container(`[`)
		for i, item in value {
			if i > 0 {
				e.sb.write_byte(`,`)
			}
			e.write_newline()
			e.encode_value(item)
		}
		e.close_container(`]`, value.len == 0)
	} $else $if $typeof(T).kind == TypeInfoKind.fixed_array {
		e.open_container(`[`)
		for i in 0..$typeof(T).length {
			if i > 0 {
				e.sb.write_byte(`,`)
			}
			e.write_newline()
			e.encode_value(value[i])
		}
		e.close_container(`]`, $typeof(T).length == 0)
	} $else $if $typeof(T).kind == TypeInfoKind.map {
		e.open_container(`{`)
		is_first := true
		for key, item in value {
			e.write_map_key(key, is_first)
			e.encode_value(item)
			is_first = false
		}
		e.close_container(`}`, is_first)
	} $else $if $typeof(T).kind == TypeInfoKind.struct {
		$if $typeof(T).has_method('to_json') {
			e.sb.write_string(custom_json_text(value))
		} $else {
			e.open_container(`{`)
			is_first := true
			$for field in $typeof(T).fields {
				if 'skip' !in field.attributes && !('omitempty' in field.attributes && is_empty(value.$(field.name))) {
					e.write_key(field_key(field.name, field.attributes), is_first)
					e.encode_value(value.$(field.name))
					is_first = false
				}
			}
			e.close_container(`}`, is_first)
		}
	} $else {
		$error('json.encode: type `${$typeof(T).name}` is not supported')
	}
}

// custom_json_text returns the text of the custom `to_json` method of `value` allocated by `context.temp_allocator`.
fn custom_json_text(value $T) string {
	push_context {
		context.@allocator = context.temp_allocator
		return value.to_json()
	}
	return ''
}

// utf8_rune_text returns `r` UTF-8 encoded in the 4 bytes at `buf`.
fn utf8_rune_text(r rune, buf &u8) string {
	sb := strings.new_builder(4, context.temp_allocator)
	sb.write_rune(r)
	n := sb.len
	mem.memcpy(buf, sb.data, isize(n))
	return string{
		str: buf
		len: u32(n)
	}
}

// is_empty returns `true` if `value` is zero, empty or `nil`.
fn is_empty(value $T) bool {
	$if $typeof(T).name == $typeof(Any).name {
		return value.kind == .null
	} $else $if $typeof(T).kind == TypeInfoKind.string || $typeof(T).kind == TypeInfoKind.array || $typeof(T).kind == TypeInfoKind.map {
		return value.len == 0
	} $else $if $typeof(T).name == 'bool' {
		return !value
	} $else $if $typeof(T).kind == TypeInfoKind.pointer {
		return value == nil
	} $else $if $typeof(T).kind == TypeInfoKind.primitive || $typeof(T).kind == TypeInfoKind.enum || $typeof(T).kind == TypeInfoKind.rune {
		return value == T(0)
	} $else {
		return false
	}
}
