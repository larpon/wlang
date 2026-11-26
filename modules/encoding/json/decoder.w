// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strconv
$import strings

c_depth_max :: 100 // max nesting level of arrays and objects
c_chunk_size :: 64 * 1024 // bytes of the text chunks of a `Doc`

// Decoder decodes JSON text into W values
struct Decoder {
	src        &u8
	len        int
	pos        int
	depth      int
	scratch    strings.Builder // decoded strings with escape sequences
	stack      []Any // values of arrays and maps being decoded
	no_items   []Any // `items` of values without any
	// keys, strings and numbers are in chunks of memory for speed gains
	is_doc     bool
	chunks     []&u8
	chunk      &u8
	chunk_left int
}

struct NumberSpan {
	start  int
	end    int
	is_int bool
}

fn make_decoder(text string) Decoder {
	d := Decoder{
		src:      text.str
		len:      int(text.len)
		scratch:  strings.new_builder(0, context.@allocator)
		stack:    []Any{}
		no_items: []Any{}
		chunks:   []&u8{}
	}

	// a UTF-8 byte order mark is ignored
	if d.len >= 3 && d.src[0] == 0xEF && d.src[1] == 0xBB && d.src[2] == 0xBF {
		d.pos = 3
	}
	return d
}

// free frees the memory of `d`.
fn (d &Decoder) free() {
	d.scratch.free()
	d.stack.free()
	d.chunks.free()
}

// free_chunks frees the text chunks with `context.@allocator`.
fn (d &Decoder) free_chunks() {
	for chunk in d.chunks {
		context.@allocator.free(chunk)
	}
	d.chunks.clear()
}

// error_at returns an error with `msg` and the line and column of byte `pos`.
fn (d &Decoder) error_at(msg string, pos int) IError {
	line := 1
	column := 1
	for i in 0..pos {
		if d.src[i] == `\n` {
			line++
			column = 1
		} else {
			column++
		}
	}
	return IError{
		code:    pos
		message: 'json: ${msg} at line ${line}, column ${column}'@error
	}
}

// error_here returns an error with `msg` at the current byte.
fn (d &Decoder) error_here(msg string) IError {
	if d.pos >= d.len {
		return d.error_at('unexpected end of text', d.pos)
	}
	return d.error_at(msg, d.pos)
}

@[inline]
fn (d &Decoder) skip_whitespace() {
	src := d.src
	end := d.len
	pos := d.pos
	for pos < end {
		c := src[pos]
		if c != ` ` && c != `\n` && c != `\r` && c != `\t` {
			break
		}
		pos++
	}
	d.pos = pos
}

// peek returns the next byte that is not whitespace, or `0` at the end of the text.
@[inline]
fn (d &Decoder) peek() u8 {
	d.skip_whitespace()
	if d.pos < d.len {
		return d.src[d.pos]
	}
	return 0
}

// check_end checks that only whitespace follows the decoded value.
fn (d &Decoder) check_end() ! {
	d.skip_whitespace()
	if d.pos < d.len {
		return d.error_at('unexpected data after value', d.pos)
	}
}

// open_container checks that `open` is next and returns `true` if the container is empty.
fn (d &Decoder) open_container(open u8, close u8) !bool {
	if d.peek() != open {
		return d.error_here(if open == `[` { 'expected array' } else { 'expected object' })
	}
	if d.depth >= c_depth_max {
		return d.error_at('nesting too deep', d.pos)
	}
	d.depth++
	d.pos++
	if d.peek() == close {
		d.pos++
		d.depth--
		return true
	}
	return false
}

// next_element returns `true` if a `,` follows, or `false` if `close` ends the container.
fn (d &Decoder) next_element(close u8) !bool {
	c := d.peek()
	if c == `,` {
		d.pos++
		return true
	}
	if c == close {
		d.pos++
		d.depth--
		return false
	}
	return d.error_here(if close == `]` { 'expected `,` or `]`' } else { 'expected `,` or `}`' })
}

// object_key returns the next object key and skips the trailing `:`.
// NOTE: returned `string` is only valid until the next string is decoded!
fn (d &Decoder) object_key() !string {
	if d.peek() != `"` {
		return d.error_here('expected string key')
	}
	key := d.string_view()!
	if d.peek() != `:` {
		return d.error_here('expected `:`')
	}
	d.pos++
	return key
}

// literal checks that `word` is next.
fn (d &Decoder) literal(word string) ! {
	n := int(word.len)
	if d.pos + n > d.len {
		return d.error_at('unexpected end of text', d.len)
	}
	for i in 0..n {
		if d.src[d.pos + i] != word.str[i] {
			return d.error_at('invalid literal', d.pos)
		}
	}
	d.pos += n
}

// is_null returns `true` and skips a `null` if one is next.
fn (d &Decoder) is_null() !bool {
	if d.peek() == `n` {
		d.literal('null')!
		return true
	}
	return false
}

// string_view returns the next string with escape sequences decoded.
// NOTE: returned `string` is only valid until the next string is decoded!
fn (d &Decoder) string_view() !string {
	if d.pos >= d.len || d.src[d.pos] != `"` {
		return d.error_here('expected string')
	}
	src := d.src
	end := d.len
	start := d.pos + 1
	pos := start
	for pos < end {
		c := src[pos]
		if c >= 0x20 && c != `"` && c != `\\` && c < 0x80 {
			pos++
			continue
		}
		if c == `"` {
			d.pos = pos + 1
			return string{
				str: src + start
				len: u32(pos - start)
			}
		}
		if c == `\\` {
			d.pos = pos
			return d.string_with_escapes(start)
		}
		if c < 0x20 {
			return d.error_at('control character in string', pos)
		}
		n := utf8_sequence_len(src, pos, end)
		if n == 0 {
			return d.error_at('invalid UTF-8 in string', pos)
		}
		pos += n
	}
	return d.error_at('unterminated string', start - 1)
}

// string_with_escapes returns the string starting at `start` decoded into the scratch buffer.
fn (d &Decoder) string_with_escapes(start int) !string {
	d.scratch.clear()
	d.scratch.write_ptr(d.src + start, d.pos - start)
	for d.pos < d.len {
		c := d.src[d.pos]
		if c == `"` {
			d.pos++
			return d.scratch.str_view()
		}
		if c == `\\` {
			d.pos++
			if d.pos >= d.len {
				break
			}
			escaped := d.src[d.pos]
			d.pos++
			match escaped {
				`"` { d.scratch.write_u8(`"`) }
				`\\` { d.scratch.write_u8(`\\`) }
				`/` { d.scratch.write_u8(`/`) }
				`b` { d.scratch.write_u8(0x08) }
				`f` { d.scratch.write_u8(0x0C) }
				`n` { d.scratch.write_u8(`\n`) }
				`r` { d.scratch.write_u8(`\r`) }
				`t` { d.scratch.write_u8(`\t`) }
				`u` { d.scratch.write_rune(d.unicode_escape()!) }
				else { return d.error_at('invalid escape sequence', d.pos - 2) }
			}
			continue
		}
		if c < 0x20 {
			return d.error_at('control character in string', d.pos)
		}
		run_start := d.pos
		if c < 0x80 {
			d.pos++
		} else {
			n := utf8_sequence_len(d.src, d.pos, d.len)
			if n == 0 {
				return d.error_at('invalid UTF-8 in string', d.pos)
			}
			d.pos += n
		}
		// the plain ASCII after it is copied in one go
		for d.pos < d.len {
			plain := d.src[d.pos]
			if plain == `"` || plain == `\\` || plain < 0x20 || plain >= 0x80 {
				break
			}
			d.pos++
		}
		d.scratch.write_ptr(d.src + run_start, d.pos - run_start)
	}
	return d.error_at('unterminated string', start - 1)
}

// hex4 returns the value of the 4 hex digits at the current byte.
fn (d &Decoder) hex4() !rune {
	if d.pos + 4 > d.len {
		return d.error_at('unexpected end of text', d.len)
	}
	value := u32(0)
	for i in 0..4 {
		c := d.src[d.pos + i]
		digit := u32(0)
		if c >= `0` && c <= `9` {
			digit = u32(c - `0`)
		} else if c >= `a` && c <= `f` {
			digit = u32(c - `a` + 10)
		} else if c >= `A` && c <= `F` {
			digit = u32(c - `A` + 10)
		} else {
			return d.error_at('invalid `\\u` escape', d.pos + i)
		}
		value = (value << 4) | digit
	}
	d.pos += 4
	return rune(value)
}

// unicode_escape returns the code point of a `\u` escape.
// A UTF-16 surrogate pair is two escapes.
fn (d &Decoder) unicode_escape() !rune {
	start := d.pos - 2
	cp := d.hex4()!
	if cp >= 0xDC00 && cp <= 0xDFFF {
		return d.error_at('lone UTF-16 surrogate', start)
	}
	if cp < 0xD800 || cp > 0xDBFF {
		return cp
	}
	if d.pos + 2 > d.len || d.src[d.pos] != `\\` || d.src[d.pos + 1] != `u` {
		return d.error_at('lone UTF-16 surrogate', start)
	}
	d.pos += 2
	low := d.hex4()!
	if low < 0xDC00 || low > 0xDFFF {
		return d.error_at('invalid UTF-16 surrogate pair', start)
	}
	return 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00)
}

// utf8_sequence_len returns the length of the valid UTF-8 sequence at `p[i]`, or `0` if it is invalid.
fn utf8_sequence_len(p &u8, i int, end int) int {
	c := p[i]
	n := 0
	if c < 0xC2 {
		return 0
	} else if c < 0xE0 {
		n = 2
	} else if c < 0xF0 {
		n = 3
	} else if c < 0xF5 {
		n = 4
	} else {
		return 0
	}
	if i + n > end {
		return 0
	}
	c1 := p[i + 1]
	if (c1 & 0xC0) != 0x80 {
		return 0
	}
	// overlong encodings, UTF-16 surrogates and code points above `0x10FFFF` are invalid
	if (c == 0xE0 && c1 < 0xA0) || (c == 0xED && c1 > 0x9F) || (c == 0xF0 && c1 < 0x90) || (c == 0xF4 && c1 > 0x8F) {
		return 0
	}
	for k in 2..n {
		if (p[i + k] & 0xC0) != 0x80 {
			return 0
		}
	}
	return n
}

@[inline]
fn is_digit(c u8) bool {
	return c >= `0` && c <= `9`
}

// number returns the span of the next number.
fn (d &Decoder) number() !NumberSpan {
	start := d.pos
	if d.pos < d.len && d.src[d.pos] == `-` {
		d.pos++
	}
	if d.pos >= d.len {
		return d.error_at('unexpected end of text', d.pos)
	}
	if d.src[d.pos] == `0` {
		d.pos++
	} else if d.src[d.pos] >= `1` && d.src[d.pos] <= `9` {
		for d.pos < d.len && is_digit(d.src[d.pos]) {
			d.pos++
		}
	} else {
		return d.error_at('invalid number', start)
	}
	is_int := true
	if d.pos < d.len && d.src[d.pos] == `.` {
		d.pos++
		if d.pos >= d.len || !is_digit(d.src[d.pos]) {
			return d.error_at('invalid number', start)
		}
		for d.pos < d.len && is_digit(d.src[d.pos]) {
			d.pos++
		}
		is_int = false
	}
	if d.pos < d.len && (d.src[d.pos] == `e` || d.src[d.pos] == `E`) {
		d.pos++
		if d.pos < d.len && (d.src[d.pos] == `+` || d.src[d.pos] == `-`) {
			d.pos++
		}
		if d.pos >= d.len || !is_digit(d.src[d.pos]) {
			return d.error_at('invalid number', start)
		}
		for d.pos < d.len && is_digit(d.src[d.pos]) {
			d.pos++
		}
		is_int = false
	}
	return NumberSpan{
		start:  start
		end:    d.pos
		is_int: is_int
	}
}

@[inline]
fn (d &Decoder) span_text(span NumberSpan) string {
	return string{
		str: d.src + span.start
		len: u32(span.end - span.start)
	}
}

// f64_number returns the next number as an `f64`.
fn (d &Decoder) f64_number() !f64 {
	if d.peek() != `-` && !is_digit(d.peek()) {
		return d.error_here('expected number')
	}
	span := d.number()!
	return strconv.atof64(d.span_text(span)) or { return d.error_at('invalid number', span.start) }
}

// int_number returns the next number in a `u64`.
// The number must fit in an integer of `bits` bits, signed if `is_signed`.
fn (d &Decoder) int_number(bits int, is_signed bool) !u64 {
	if d.peek() != `-` && !is_digit(d.peek()) {
		return d.error_here('expected number')
	}
	span := d.number()!
	is_negative := d.src[span.start] == `-`
	magnitude := u64(0)
	if span.is_int {
		for i in (if is_negative { span.start + 1 } else { span.start })..span.end {
			digit := u64(d.src[i] - `0`)
			if magnitude > (u64(0xFFFFFFFFFFFFFFFF) - digit) / 10 {
				return d.error_at('number out of range', span.start)
			}
			magnitude = magnitude * 10 + digit
		}
	} else {
		// `1.0` and `1e3` are integers too
		f := strconv.atof64(d.span_text(span)) or { return d.error_at('invalid number', span.start) }
		if f < 0 {
			f = -f
		}
		if f != f || f >= 18446744073709551616.0 {
			return d.error_at('number out of range', span.start)
		}
		magnitude = u64(f)
		if f64(magnitude) != f {
			return d.error_at('number is not an integer', span.start)
		}
	}
	if magnitude == 0 {
		return 0
	}
	if !is_signed {
		if is_negative || (bits < 64 && magnitude >> u64(bits) != 0) {
			return d.error_at('number out of range', span.start)
		}
		return magnitude
	}
	limit := u64(1) << u64(bits - 1)
	if (is_negative && magnitude > limit) || (!is_negative && magnitude >= limit) {
		return d.error_at('number out of range', span.start)
	}
	if is_negative {
		return u64(0) - magnitude
	}
	return magnitude
}

// skip_value checks the next value and skips it.
fn (d &Decoder) skip_value() ! {
	c := d.peek()
	match c {
		`{` {
			if d.open_container(`{`, `}`)! {
				return
			}
			for {
				d.object_key()!
				d.skip_value()!
				if !d.next_element(`}`)! {
					return
				}
			}
		}
		`[` {
			if d.open_container(`[`, `]`)! {
				return
			}
			for {
				d.skip_value()!
				if !d.next_element(`]`)! {
					return
				}
			}
		}
		`"` {
			d.string_view()!
		}
		`t` {
			d.literal('true')!
		}
		`f` {
			d.literal('false')!
		}
		`n` {
			d.literal('null')!
		}
		else {
			if c != `-` && !is_digit(c) {
				return d.error_here('expected value')
			}
			d.number()!
		}
	}
}

// any_value decodes the next value into `dst`.
fn (d &Decoder) any_value(dst &Any) ! {
	start := d.stack.len
	d.push_value('')!
	*dst = d.stack[start]
	d.stack.trim(start)
}

// push_value pushes the next value with `key` to the stack.
fn (d &Decoder) push_value(key string) ! {
	c := d.peek()
	match c {
		`{` {
			index := d.stack.len
			d.push(.map, key)
			if !d.open_container(`{`, `}`)! {
				for {
					item_key := d.copy_text(d.object_key()!)
					d.push_value(item_key)!
					if !d.next_element(`}`)! {
						break
					}
				}
			}
			d.stack[index].items = d.stack_items(index + 1)
		}
		`[` {
			index := d.stack.len
			d.push(.array, key)
			if !d.open_container(`[`, `]`)! {
				for {
					d.push_value('')!
					if !d.next_element(`]`)! {
						break
					}
				}
			}
			d.stack[index].items = d.stack_items(index + 1)
		}
		`"` {
			text := d.copy_text(d.string_view()!)
			d.push(.string, key).text_value = text
		}
		`t` {
			d.literal('true')!
			d.push(.bool, key).bool_value = true
		}
		`f` {
			d.literal('false')!
			d.push(.bool, key)
		}
		`n` {
			d.literal('null')!
			d.push(.null, key)
		}
		else {
			if c != `-` && !is_digit(c) {
				return d.error_here('expected value')
			}
			span := d.number()!
			text := d.copy_text(d.span_text(span))
			d.push(.number, key).text_value = text
		}
	}
}

// push pushes a new value of `kind` with `key` to the stack and returns it.
// NOTE: returned value is only valid until the next value is pushed
@[inline]
fn (d &Decoder) push(kind AnyKind, key string) &Any {
	if d.stack.len >= d.stack.cap {
		d.stack.ensure_cap(d.stack.len + 1)
	}
	slot := &Any(&u8(d.stack.data) + isize(d.stack.len) * isize($sizeof(Any)))
	slot.kind = kind
	slot.bool_value = false
	slot.key = key
	slot.text_value = ''
	slot.items = d.no_items
	d.stack.len++
	return slot
}

// copy_text returns a copy of `s`.
// The copy is in the text chunks if the values are decoded for a `Doc`.
// TODO: empty `s` is returned as `''` without allocation...
fn (d &Decoder) copy_text(s string) string {
	n := int(s.len)
	if n == 0 {
		return ''
	}
	if !d.is_doc {
		return s.clone()
	}
	dst := &u8(nil)
	if n >= c_chunk_size {
		dst = context.@allocator.alloc(u64(n + 1))
		d.chunks << dst
	} else {
		if n + 1 > d.chunk_left {
			d.chunk = context.@allocator.alloc(u64(c_chunk_size))
			d.chunks << d.chunk
			d.chunk_left = c_chunk_size
		}
		dst = d.chunk
		d.chunk = d.chunk + (n + 1)
		d.chunk_left -= n + 1
	}
	mem.memcpy(dst, s.str, isize(n))
	dst[n] = 0
	return string{
		str: dst
		len: u32(n)
	}
}

// stack_items removes the values from `start` on the stack and returns them in a new array.
fn (d &Decoder) stack_items(start int) []Any {
	n := d.stack.len - start
	items := []Any{cap: n}
	if n > 0 {
		mem.memcpy(items.data, &d.stack[start], isize(n) * isize($sizeof(Any)))
		items.len = n
		d.stack.trim(start)
	}
	return items
}

// decode_value decodes the next value into `dst`.
// A `null` leaves `dst` unchanged.
fn (d &Decoder) decode_value(dst &$T) ! {
	$if $typeof(T).name == $typeof(Any).name {
		d.any_value(dst)!
	} $else {
		if d.is_null()! {
			return
		}
		$if $typeof(T).kind == TypeInfoKind.string {
			*dst = d.string_view()!.clone()
		} $else $if $typeof(T).name == 'bool' {
			c := d.peek()
			if c == `t` {
				d.literal('true')!
				*dst = true
			} else if c == `f` {
				d.literal('false')!
				*dst = false
			} else {
				return d.error_here('expected `true` or `false`')
			}
		} $else $if $typeof(T).name == 'f64' || $typeof(T).name == 'f32' {
			*dst = T(d.f64_number()!)
		} $else $if $typeof(T).kind == TypeInfoKind.primitive {
			*dst = T(d.int_number($typeof(T).size * 8, $typeof(T).is_signed)!)
		} $else $if $typeof(T).kind == TypeInfoKind.rune {
			start := d.pos
			text := d.string_view()!
			n := utf8_sequence_len(text.str, 0, int(text.len))
			if text.len == 1 && text.str[0] < 0x80 {
				*dst = rune(text.str[0])
			} else if n > 0 && n == int(text.len) {
				*dst = text.runes(context.temp_allocator)[0]
			} else {
				return d.error_at('expected string with one character', start)
			}
		} $else $if $typeof(T).kind == TypeInfoKind.enum {
			d.decode_enum(dst)!
		} $else $if $typeof(T).kind == TypeInfoKind.array {
			// the array is new since `dst` can share its memory with another array
			items := T{}
			d.decode_array(&items)!
			*dst = items
		} $else $if $typeof(T).kind == TypeInfoKind.fixed_array {
			d.decode_fixed_array(dst)!
		} $else $if $typeof(T).kind == TypeInfoKind.map {
			items := T{}
			d.decode_map(&items)!
			*dst = items
		} $else $if $typeof(T).kind == TypeInfoKind.struct {
			$if $typeof(T).has_method('from_json') {
				value := Any{}
				d.any_value(&value)!
				dst.from_json(value)
				value.free(context.@allocator)
			} $else {
				d.decode_struct(dst)!
			}
		} $else {
			$error('json.decode: type `${$typeof(T).name}` is not supported')
		}
	}
}

// decode_enum decodes a variant name or value into `dst`.
fn (d &Decoder) decode_enum(dst &$T) ! {
	if d.peek() == `"` {
		start := d.pos
		name := d.string_view()!
		$for variant in $typeof(T).variants {
			if name == variant.name {
				*dst = T(variant.value)
				return
			}
		}
		return d.error_at('unknown enum value', start)
	}
	*dst = T(i64(d.int_number(64, true)!))
}

fn (d &Decoder) decode_array(dst &[]$E) ! {
	if d.open_container(`[`, `]`)! {
		return
	}
	for {
		item := E{}
		d.decode_value(&item)!
		dst << item
		if !d.next_element(`]`)! {
			return
		}
	}
}

fn (d &Decoder) decode_fixed_array(dst &$T) ! {
	if d.open_container(`[`, `]`)! {
		return
	}
	i := 0
	for {
		if i >= $typeof(T).length {
			d.skip_whitespace()
			return d.error_here('too many array elements')
		}
		d.decode_value(&(*dst)[i])!
		i++
		if !d.next_element(`]`)! {
			return
		}
	}
}

fn (d &Decoder) decode_map(dst &#[$K]$V) ! {
	if d.open_container(`{`, `}`)! {
		return
	}
	for {
		key_start := d.pos
		key_text := d.object_key()!
		key := K{}
		$if $typeof(K).kind == TypeInfoKind.string {
			key = key_text.clone()
		} $else $if $typeof(K).kind == TypeInfoKind.primitive {
			key_decoder := make_decoder(key_text)
			$if $typeof(K).name == 'f64' || $typeof(K).name == 'f32' {
				key = K(key_decoder.f64_number() or { return d.error_at('invalid number key', key_start) })
			} $else {
				key = K(key_decoder.int_number($typeof(K).size * 8, $typeof(K).is_signed) or {
					return d.error_at('invalid number key', key_start)
				})
			}
			key_decoder.check_end() or { return d.error_at('invalid number key', key_start) }
		} $else {
			$error('json.decode: map key type `${$typeof(K).name}` is not supported')
		}
		item := V{}
		d.decode_value(&item)!
		dst[key] = item
		if !d.next_element(`}`)! {
			return
		}
	}
}

fn (d &Decoder) decode_struct(dst &$T) ! {
	// TODO: `@[required]` is only checked for the first 64 fields...
	found := u64(0)
	if !d.open_container(`{`, `}`)! {
		for {
			key := d.object_key()!
			is_field := false
			field_index := 0
			$for field in $typeof(T).fields {
				if !is_field && key == field_key(field.name, field.attributes) && 'skip' !in field.attributes {
					is_field = true
					if field_index < 64 {
						found |= u64(1) << u64(field_index)
					}
					d.decode_value(&dst.$(field.name))!
				}
				field_index++
			}
			if !is_field {
				d.skip_value()!
			}
			if !d.next_element(`}`)! {
				break
			}
		}
	}
	field_index := 0
	$for field in $typeof(T).fields {
		if field_index < 64 && found & (u64(1) << u64(field_index)) == 0 && 'required' in field.attributes {
			return error('json: missing required field `${field_key(field.name, field.attributes)}`'@error)
		}
		field_index++
	}
}

// field_key returns the JSON key of field `name`.
fn field_key(name string, attributes []string) string {
	for attr in attributes {
		if attr.starts_with('json:') {
			// key is a view of `json: key` with spaces trimmed (no allocation)
			start := 5
			end := int(attr.len)
			for start < end && attr.str[start] == ` ` {
				start++
			}
			for end > start && attr.str[end - 1] == ` ` {
				end--
			}
			return string{
				str: attr.str + start
				len: u32(end - start)
			}
		}
	}
	return name
}
