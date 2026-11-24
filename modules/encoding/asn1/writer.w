// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import math.big
$import time
$import encoding.utf8.validate

// Writer appends DER elements to a byte buffer
pub struct Writer {
	buf        []u8
	length_pos []int // offsets of length bytes of open constructed values
}

// make_writer returns an empty `Writer` allocating via `a`.
pub fn make_writer(a mem.Allocator) Writer {
	alloc :: __pick_allocator(a, context.@allocator)
	return Writer{
		buf:        []u8{cap: 256, @allocator: alloc}
		length_pos: []int{cap: 8, @allocator: alloc}
	}
}

// free frees buffers of `w`.
pub fn (w &Writer) free() {
	w.buf.free()
	w.length_pos.free()
}

// bytes returns a view of the DER bytes written to `w`, or an error if a constructed value is open.
pub fn (w &Writer) bytes() ![]u8 {
	if w.length_pos.len != 0 {
		return error('asn1: Writer has ${w.length_pos.len} open constructed values'@error)
	}
	return w.buf
}

// clone_bytes returns a copy of DER bytes written to `w` allocated via `a`, or an error if a constructed value is open.
pub fn (w &Writer) clone_bytes(a mem.Allocator) ![]u8 {
	alloc :: __pick_allocator(a, context.@allocator)
	return w.bytes()!.clone(alloc)
}

// begin starts a constructed value with tag byte `tag`.
pub fn (w &Writer) begin(tag u8) ! {
	check_tag(tag)!
	w.open(tag)
}

// begin_sequence starts a SEQUENCE.
pub fn (w &Writer) begin_sequence() {
	w.open(c_tag_sequence)
}

// begin_set starts a SET.
// NOTE: end a SET OF with `end_set_of`
pub fn (w &Writer) begin_set() {
	w.open(c_tag_set)
}

// begin_explicit starts an EXPLICIT context specific tag `number`.
pub fn (w &Writer) begin_explicit(number int) ! {
	w.open(context_tag(number, true)!)
}

// end ends innermost constructed value, or returns an error if no value is open.
pub fn (w &Writer) end() ! {
	if w.length_pos.len == 0 {
		return error('asn1: Writer.end without begin'@error)
	}
	pos :: w.length_pos[w.length_pos.len - 1]
	w.length_pos.trim(w.length_pos.len - 1)
	length :: w.buf.len - pos - 1
	if length < 0x80 {
		w.buf[pos] = u8(length)
		return
	}
	count :: length_byte_count(length)
	for _ in 0..count {
		w.buf << 0
	}
	data := &u8(w.buf.data)
	mem.memmove(data + isize(pos + 1 + count), data + isize(pos + 1), isize(length))
	w.buf[pos] = 0x80 | u8(count)
	for i in 0..count {
		w.buf[pos + 1 + i] = u8(length >> (8 * (count - 1 - i)))
	}
}

// end_set_of ends innermost constructed value and sorts its elements in DER SET OF order.
pub fn (w &Writer) end_set_of() ! {
	if w.length_pos.len == 0 {
		return error('asn1: Writer.end_set_of without begin'@error)
	}
	start :: w.length_pos[w.length_pos.len - 1] + 1
	content := w.buf.slice_clone(start, w.buf.len)
	defer {
		content.free()
	}
	elements := []Element{}
	defer {
		elements.free()
	}
	reader := make_reader(content)
	for !reader.is_empty() {
		element :: reader.read_element() or {
			return error('asn1: SET OF has an invalid element: ${err.msg()}'@error)
		}
		elements << element
	}
	// insertion sort, SET OF values are few
	for i in 1..elements.len {
		current :: elements[i]
		j := i - 1
		for j >= 0 && compare_bytes(elements[j].raw, current.raw) > 0 {
			elements[j + 1] = elements[j]
			j--
		}
		elements[j + 1] = current
	}
	w.buf.trim(start)
	for element in elements {
		w.write_raw(element.raw)
	}
	w.end()!
}

// write_element writes a primitive element with tag byte `tag` and `content`.
pub fn (w &Writer) write_element(tag u8, content []u8) ! {
	check_tag(tag)!
	w.append_element(tag, content)
}

// write_raw writes pre encoded `der` bytes.
pub fn (w &Writer) write_raw(der []u8) {
	w.append_bytes(&u8(der.data), der.len)
}

// write_integer_i64 writes INTEGER `value`.
pub fn (w &Writer) write_integer_i64(value i64) {
	w.append_integer(c_tag_integer, value)
}

// write_enumerated writes ENUMERATED `value`.
pub fn (w &Writer) write_enumerated(value i64) {
	w.append_integer(c_tag_enumerated, value)
}

// write_integer_bytes writes a non negative INTEGER of big endian `magnitude`.
pub fn (w &Writer) write_integer_bytes(magnitude []u8) {
	start := 0
	for start < magnitude.len && magnitude[start] == 0 {
		start++
	}
	if start == magnitude.len {
		w.append_element(c_tag_integer, [u8(0)])
		return
	}
	needs_zero :: magnitude[start] >= 0x80
	length :: magnitude.len - start + if needs_zero { 1 } else { 0 }
	w.buf << c_tag_integer
	w.write_length(length)
	if needs_zero {
		w.buf << 0
	}
	w.write_raw(magnitude.slice_view(start, magnitude.len))
}

// write_big_integer writes INTEGER `value`.
pub fn (w &Writer) write_big_integer(value &big.Integer) {
	result := value.bytes()
	defer {
		result.bytes.free()
	}
	if result.signum >= 0 {
		w.write_integer_bytes(result.bytes)
		return
	}
	// two's complement of the magnitude + 1 byte for the sign
	encoded := []u8{len: result.bytes.len + 1}
	defer {
		encoded.free()
	}
	carry := 1
	for i := result.bytes.len - 1; i >= -1; i-- {
		b :: if i >= 0 { result.bytes[i] } else { u8(0) }
		sum :: int(~b) + carry
		encoded[i + 1] = u8(sum & 0xff)
		carry = sum >> 8
	}
	start := 0
	for start < encoded.len - 1 && encoded[start] == 0xff && encoded[start + 1] >= 0x80 {
		start++
	}
	w.append_element(c_tag_integer, encoded.slice_view(start, encoded.len))
}

// write_boolean writes BOOLEAN `value`.
pub fn (w &Writer) write_boolean(value bool) {
	w.buf << c_tag_boolean
	w.buf << 1
	w.buf << if value { u8(0xff) } else { u8(0) }
}

// write_null writes NULL.
pub fn (w &Writer) write_null() {
	w.buf << c_tag_null
	w.buf << 0
}

// write_oid writes OBJECT IDENTIFIER `oid` given in dotted form, like `1.2.840.113549`.
pub fn (w &Writer) write_oid(oid string) ! {
	arcs := parse_oid_arcs(oid)!
	defer {
		arcs.free()
	}
	content := []u8{cap: 32}
	defer {
		content.free()
	}
	append_base128(&content, arcs[0] * 40 + arcs[1])
	for i in 2..arcs.len {
		append_base128(&content, arcs[i])
	}
	w.append_element(c_tag_oid, content)
}

// write_octet_string writes OCTET STRING `data`.
pub fn (w &Writer) write_octet_string(data []u8) {
	w.append_element(c_tag_octet_string, data)
}

// write_bit_string writes BIT STRING `data` with `unused_bits` unused zero bits in last byte.
pub fn (w &Writer) write_bit_string(data []u8, unused_bits int) ! {
	check_unused_bits(data, unused_bits)!
	w.buf << c_tag_bit_string
	w.write_length(data.len + 1)
	w.buf << u8(unused_bits)
	w.write_raw(data)
}

// write_string writes UTF-8 `text` as string type `tag`, or returns an error if `text` does not fit the type.
// NOTE: T61String is written as Latin-1, BMPString as UTF-16 and UniversalString as UTF-32
pub fn (w &Writer) write_string(tag u8, text string) ! {
	if !validate.utf8_string(text) {
		return error('asn1: string is not valid UTF-8'@error)
	}
	match tag {
		c_tag_utf8_string, c_tag_numeric_string, c_tag_printable_string, c_tag_ia5_string, c_tag_visible_string {
			check_string_bytes(tag, text.str, int(text.len))!
			w.buf << tag
			w.write_length(int(text.len))
			w.append_bytes(text.str, int(text.len))
			return
		}
		c_tag_t61_string, c_tag_bmp_string, c_tag_universal_string {}
		else {
			return error('asn1: tag 0x${tag:x} is not a string type'@error)
		}
	}
	runes := text.runes()
	defer {
		runes.free()
	}
	content := []u8{cap: runes.len * 4}
	defer {
		content.free()
	}
	for r in runes {
		code :: u32(r)
		if tag == c_tag_t61_string {
			if code > 0xff {
				return error('asn1: T61String can only contain Latin-1 characters'@error)
			}
			content << u8(code)
		} else if tag == c_tag_universal_string {
			content << u8(code >> 24)
			content << u8(code >> 16)
			content << u8(code >> 8)
			content << u8(code)
		} else if code >= 0x10000 {
			high :: u32(0xd800) + ((code - 0x10000) >> 10)
			low :: u32(0xdc00) + ((code - 0x10000) & 0x3ff)
			content << u8(high >> 8)
			content << u8(high & 0xff)
			content << u8(low >> 8)
			content << u8(low & 0xff)
		} else {
			content << u8(code >> 8)
			content << u8(code & 0xff)
		}
	}
	w.append_element(tag, content)
}

// write_time writes `t` like RFC 5280, as UTCTime for years 1950 to 2049 and GeneralizedTime otherwise.
pub fn (w &Writer) write_time(t time.Time) ! {
	if t.year >= 1950 && t.year < 2050 {
		w.write_utc_time(t)!
	} else {
		w.write_generalized_time(t)!
	}
}

// write_utc_time writes `t` in whole seconds as UTCTime `YYMMDDHHMMSSZ`, or returns an error if its year is not
// 1950 to 2049.
pub fn (w &Writer) write_utc_time(t time.Time) ! {
	if t.year < 1950 || t.year > 2049 {
		return error('asn1: UTCTime year must be 1950 to 2049, got ${t.year}'@error)
	}
	w.buf << c_tag_utc_time
	w.buf << 13
	w.write_digits(t.year % 100, 2)
	w.write_time_rest(t)
}

// write_generalized_time writes `t` in whole seconds as GeneralizedTime `YYYYMMDDHHMMSSZ`, or returns an error if
// its year is not 0 to 9999.
pub fn (w &Writer) write_generalized_time(t time.Time) ! {
	if t.year < 0 || t.year > 9999 {
		return error('asn1: GeneralizedTime year must be 0 to 9999, got ${t.year}'@error)
	}
	w.buf << c_tag_generalized_time
	w.buf << 15
	w.write_digits(t.year, 4)
	w.write_time_rest(t)
}

fn (w &Writer) open(tag u8) {
	w.buf << tag
	w.length_pos << w.buf.len
	w.buf << 0
}

fn (w &Writer) append_element(tag u8, content []u8) {
	w.buf << tag
	w.write_length(content.len)
	w.write_raw(content)
}

fn (w &Writer) append_bytes(data &u8, len int) {
	if len == 0 {
		return
	}
	at :: w.buf.len
	w.buf.ensure_cap(at + len)
	w.buf.len = at + len
	mem.memcpy(&u8(w.buf.data) + isize(at), data, isize(len))
}

fn (w &Writer) append_integer(tag u8, value i64) {
	count := 8
	for count > 1 {
		top :: (value >> (8 * (count - 1))) & 0xff
		next_high_bit :: (value >> (8 * (count - 1) - 1)) & 1
		if (top == 0 && next_high_bit == 0) || (top == 0xff && next_high_bit == 1) {
			count--
			continue
		}
		break
	}
	w.buf << tag
	w.buf << u8(count)
	for i in 0..count {
		w.buf << u8((value >> (8 * (count - 1 - i))) & 0xff)
	}
}

fn (w &Writer) write_time_rest(t time.Time) {
	w.write_digits(t.month, 2)
	w.write_digits(t.day, 2)
	w.write_digits(t.hour, 2)
	w.write_digits(t.minute, 2)
	w.write_digits(t.second, 2)
	w.buf << `Z`
}

fn (w &Writer) write_digits(value int, count int) {
	divisor := 1
	for _ in 1..count {
		divisor *= 10
	}
	for divisor > 0 {
		w.buf << u8(`0` + (value / divisor) % 10)
		divisor /= 10
	}
}

fn (w &Writer) write_length(length int) {
	if length < 0x80 {
		w.buf << u8(length)
		return
	}
	count :: length_byte_count(length)
	w.buf << (0x80 | u8(count))
	for i in 0..count {
		w.buf << u8(length >> (8 * (count - 1 - i)))
	}
}

fn length_byte_count(length int) int {
	count := 1
	for (length >> (8 * count)) != 0 {
		count++
	}
	return count
}

fn append_base128(out &[]u8, value u64) {
	count := 1
	for count < 10 && (value >> (7 * count)) != 0 {
		count++
	}
	for i := count - 1; i >= 0; i-- {
		b := u8((value >> (7 * i)) & 0x7f)
		if i > 0 {
			b |= 0x80
		}
		out << b
	}
}

// compare_bytes returns a negative number, `0` or a positive number if `x` sorts before, equal to or after `y`.
fn compare_bytes(x []u8, y []u8) int {
	count :: if x.len < y.len { x.len } else { y.len }
	for i in 0..count {
		if x[i] != y[i] {
			return int(x[i]) - int(y[i])
		}
	}
	return x.len - y.len
}
