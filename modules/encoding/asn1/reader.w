// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import math.big
$import time

// NOTE: a `read_x` method that returns an error does not move past the element
pub struct Reader {
	data []u8
	pos  int
}

// make_reader returns a `Reader` over `data`.
pub fn make_reader(data []u8) Reader {
	return Reader{
		data: data
	}
}

// is_empty returns `true` if all bytes of `r` are read.
pub fn (r &Reader) is_empty() bool {
	return r.pos >= r.data.len
}

// rest returns a view of bytes of `r` not read yet.
pub fn (r &Reader) rest() []u8 {
	return r.data.slice_view(r.pos, r.data.len)
}

// peek_tag returns tag byte of next element, or `none` if `r` is empty.
pub fn (r &Reader) peek_tag() ?u8 {
	if r.is_empty() {
		return none
	}
	return r.data[r.pos]
}

// has_tag returns `true` if next element has tag byte `tag`.
pub fn (r &Reader) has_tag(tag u8) bool {
	return !r.is_empty() && r.data[r.pos] == tag
}

// read_element returns the next `Element`.
pub fn (r &Reader) read_element() !Element {
	element :: r.element_at(r.pos)!
	r.pos += element.raw.len
	return element
}

// read_expect returns next element if its tag byte is `tag`.
pub fn (r &Reader) read_expect(tag u8) !Element {
	element :: r.peek_expect(tag)!
	r.pos += element.raw.len
	return element
}

// read_sequence returns a `Reader` over content of next SEQUENCE.
pub fn (r &Reader) read_sequence() !Reader {
	return r.read_expect(c_tag_sequence)!.reader()
}

// read_set returns a `Reader` over content of next SET.
pub fn (r &Reader) read_set() !Reader {
	return r.read_expect(c_tag_set)!.reader()
}

// read_explicit returns a `Reader` over content of next element with EXPLICIT context tag `number`.
pub fn (r &Reader) read_explicit(number int) !Reader {
	return r.read_expect(context_tag(number, true)!)!.reader()
}

// read_integer_i64 returns next INTEGER.
pub fn (r &Reader) read_integer_i64() !i64 {
	element :: r.peek_expect(c_tag_integer)!
	value :: element.integer_i64()!
	r.pos += element.raw.len
	return value
}

// read_enumerated returns next ENUMERATED.
pub fn (r &Reader) read_enumerated() !i64 {
	element :: r.peek_expect(c_tag_enumerated)!
	value :: element.integer_i64()!
	r.pos += element.raw.len
	return value
}

// read_integer_bytes returns next INTEGER as non negative big endian view, see `Element.integer_bytes`.
pub fn (r &Reader) read_integer_bytes() ![]u8 {
	element :: r.peek_expect(c_tag_integer)!
	value :: element.integer_bytes()!
	r.pos += element.raw.len
	return value
}

// read_big_integer returns next INTEGER.
pub fn (r &Reader) read_big_integer() !big.Integer {
	element :: r.peek_expect(c_tag_integer)!
	value :: element.big_integer()!
	r.pos += element.raw.len
	return value
}

// read_boolean returns next BOOLEAN.
pub fn (r &Reader) read_boolean() !bool {
	element :: r.peek_expect(c_tag_boolean)!
	value :: element.boolean()!
	r.pos += element.raw.len
	return value
}

// read_bit_string returns next BIT STRING.
pub fn (r &Reader) read_bit_string() !BitString {
	element :: r.peek_expect(c_tag_bit_string)!
	value :: element.bit_string()!
	r.pos += element.raw.len
	return value
}

// read_octet_string returns a view of content of next OCTET STRING.
pub fn (r &Reader) read_octet_string() ![]u8 {
	return r.read_expect(c_tag_octet_string)!.content
}

// read_null reads next NULL, or returns an error if it is not empty.
pub fn (r &Reader) read_null() ! {
	element :: r.peek_expect(c_tag_null)!
	if element.content.len != 0 {
		return error('asn1: NULL is not empty'@error)
	}
	r.pos += element.raw.len
}

// read_oid returns next OBJECT IDENTIFIER in dotted form.
pub fn (r &Reader) read_oid(a mem.Allocator) !string {
	element :: r.peek_expect(c_tag_oid)!
	value :: element.oid_value(a)!
	r.pos += element.raw.len
	return value
}

// read_string returns next element of a string type in UTF-8, see `Element.string_value`.
pub fn (r &Reader) read_string(a mem.Allocator) !string {
	element :: r.element_at(r.pos)!
	value :: element.string_value(a)!
	r.pos += element.raw.len
	return value
}

// read_time returns next UTCTime or GeneralizedTime.
pub fn (r &Reader) read_time() !time.Time {
	element :: r.element_at(r.pos)!
	value :: element.time_value()!
	r.pos += element.raw.len
	return value
}

// check_empty checks that all bytes of `r` are read.
pub fn (r &Reader) check_empty() ! {
	if !r.is_empty() {
		return error('asn1: trailing data'@error)
	}
}

fn (r &Reader) peek_expect(tag u8) !Element {
	if r.is_empty() {
		return error('asn1: unexpected end of data, expected tag 0x${tag:x}'@error)
	}
	if r.data[r.pos] != tag {
		return error('asn1: expected tag 0x${tag:x}, found 0x${r.data[r.pos]:x}'@error)
	}
	return r.element_at(r.pos)
}

fn (r &Reader) element_at(start int) !Element {
	if start >= r.data.len {
		return error('asn1: unexpected end of data'@error)
	}
	tag :: r.data[start]
	check_tag(tag)!
	if start + 1 >= r.data.len {
		return error('asn1: truncated length'@error)
	}
	first :: r.data[start + 1]
	header := 2
	length := 0
	if first < 0x80 {
		length = int(first)
	} else if first == 0x80 {
		return error('asn1: indefinite length is not DER'@error)
	} else {
		count :: int(first & 0x7f)
		if count > 4 {
			return error('asn1: length is too large'@error)
		}
		if start + 2 + count > r.data.len {
			return error('asn1: truncated length'@error)
		}
		if r.data[start + 2] == 0 {
			return error('asn1: length is not minimally encoded'@error)
		}
		for i in 0..count {
			length = (length << 8) | int(r.data[start + 2 + i])
		}
		if length < 0x80 || length < 0 {
			return error('asn1: length is not minimally encoded'@error)
		}
		header += count
	}
	if length > r.data.len - start - header {
		return error('asn1: value is longer than data'@error)
	}
	end :: start + header + length
	return Element{
		tag:         tag
		class:       tag & c_class_mask
		constructed: (tag & c_constructed) != 0
		number:      int(tag & c_tag_number_mask)
		content:     r.data.slice_view(start + header, end)
		raw:         r.data.slice_view(start, end)
	}
}
