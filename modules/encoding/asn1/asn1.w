// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `asn1` reads and writes ASN.1 values in DER (X.690 Distinguished Encoding Rules).
//
// NOTE: tag numbers above 30 (high tag number form) are not supported
//
// ```w
// r := asn1.make_reader(der)
// seq := r.read_sequence()!
// version := seq.read_integer_i64()!
// ```
$import mem
$import math.big
$import time
$import encoding.utf8.validate

$load './reader.w'
$load './writer.w'

pub c_class_universal :: u8(0x00)
pub c_class_application :: u8(0x40)
pub c_class_context :: u8(0x80)
pub c_class_private :: u8(0xc0)
pub c_class_mask :: u8(0xc0)
pub c_constructed :: u8(0x20) // set in tag byte of constructed value
pub c_tag_number_mask :: u8(0x1f)
pub c_tag_number_max :: 30 // largest tag number of a tag byte

pub c_tag_boolean :: u8(0x01) // BOOLEAN
pub c_tag_integer :: u8(0x02) // INTEGER
pub c_tag_bit_string :: u8(0x03) // BIT STRING
pub c_tag_octet_string :: u8(0x04) // OCTET STRING
pub c_tag_null :: u8(0x05) // NULL
pub c_tag_oid :: u8(0x06) // OBJECT IDENTIFIER
pub c_tag_enumerated :: u8(0x0a) // ENUMERATED
pub c_tag_utf8_string :: u8(0x0c) // UTF8String
pub c_tag_numeric_string :: u8(0x12) // NumericString
pub c_tag_printable_string :: u8(0x13) // PrintableString
pub c_tag_t61_string :: u8(0x14) // T61String (TeletexString)
pub c_tag_ia5_string :: u8(0x16) // IA5String
pub c_tag_utc_time :: u8(0x17) // UTCTime
pub c_tag_generalized_time :: u8(0x18) // GeneralizedTime
pub c_tag_visible_string :: u8(0x1a) // VisibleString
pub c_tag_universal_string :: u8(0x1c) // UniversalString
pub c_tag_bmp_string :: u8(0x1e) // BMPString
pub c_tag_sequence :: u8(0x30) // SEQUENCE and SEQUENCE OF, constructed
pub c_tag_set :: u8(0x31) // SET and SET OF, constructed

// Element represents one DER value.
// NOTE: `content` and `raw` are *views* into the input bytes
pub struct Element {
	tag         u8
	class       u8
	constructed bool // `tag` has `c_constructed` set
	number      int
	content     []u8 // value bytes
	raw         []u8 // tag, length and value bytes
}

// BitString represents a BIT STRING value.
// NOTE: `bytes` are a view into the input bytes
pub struct BitString {
	bytes       []u8
	unused_bits int // unused bits in the last byte
}

// context_tag returns tag byte of context specific tag `number`, 0 to `c_tag_number_max`.
// NOTE: an EXPLICIT tag or an IMPLICIT tag of a constructed type is `constructed`
pub fn context_tag(number int, constructed bool) !u8 {
	if number < 0 || number > c_tag_number_max {
		return error('asn1: context tag number must be 0 to ${c_tag_number_max}, got ${number}'@error)
	}
	tag := c_class_context | u8(number)
	if constructed {
		tag = tag | c_constructed
	}
	return tag
}

// reader returns a `Reader` over content of `e`.
pub fn (e &Element) reader() Reader {
	return make_reader(e.content)
}

// integer_i64 returns content of `e` decoded as INTEGER or ENUMERATED.
pub fn (e &Element) integer_i64() !i64 {
	check_integer(e.content)!
	if e.content.len > 8 {
		return error('asn1: INTEGER does not fit in 64 bits'@error)
	}
	value := i64(0)
	if e.content[0] >= 0x80 {
		value = -1
	}
	for b in e.content {
		value = (value << 8) | i64(b)
	}
	return value
}

// integer_bytes returns content of `e` decoded as non negative INTEGER.
// The result is a big endian view without leading zero bytes, empty for `0`.
pub fn (e &Element) integer_bytes() ![]u8 {
	check_integer(e.content)!
	if e.content[0] >= 0x80 {
		return error('asn1: INTEGER is negative'@error)
	}
	start := 0
	for start < e.content.len && e.content[start] == 0 {
		start++
	}
	return e.content.slice_view(start, e.content.len)
}

// big_integer returns content of `e` decoded as INTEGER.
pub fn (e &Element) big_integer() !big.Integer {
	check_integer(e.content)!
	if e.content[0] < 0x80 {
		return big.integer_from_bytes(e.content)
	}
	// magnitude of a negative two's complement value is `~x + 1`
	magnitude := []u8{len: e.content.len}
	defer {
		magnitude.free()
	}
	carry := 1
	for i := e.content.len - 1; i >= 0; i-- {
		sum :: int(~e.content[i]) + carry
		magnitude[i] = u8(sum & 0xff)
		carry = sum >> 8
	}
	return big.integer_from_bytes(magnitude, signum: -1)
}

// boolean returns content of `e` decoded as BOOLEAN.
pub fn (e &Element) boolean() !bool {
	if e.content.len != 1 {
		return error('asn1: BOOLEAN length is not 1'@error)
	}
	if e.content[0] == 0x00 {
		return false
	}
	if e.content[0] == 0xff {
		return true
	}
	return error('asn1: BOOLEAN is not 0x00 or 0xff'@error)
}

// bit_string returns content of `e` decoded as BIT STRING.
pub fn (e &Element) bit_string() !BitString {
	if e.content.len == 0 {
		return error('asn1: BIT STRING is empty'@error)
	}
	bits := BitString{
		bytes:       e.content.slice_view(1, e.content.len)
		unused_bits: int(e.content[0])
	}
	check_unused_bits(bits.bytes, bits.unused_bits)!
	return bits
}

// oid_value returns content of `e` decoded as OBJECT IDENTIFIER in dotted form, like `1.2.840.113549`.
pub fn (e &Element) oid_value(a mem.Allocator) !string {
	alloc :: __pick_allocator(a, context.@allocator)
	arcs := decode_oid_arcs(e.content)!
	defer {
		arcs.free()
	}
	text := []u8{cap: arcs.len * 6}
	defer {
		text.free()
	}
	digits := [20]u8{}
	for i, arc in arcs {
		if i > 0 {
			text << `.`
		}
		count := 0
		value := arc
		for {
			digits[count] = u8(`0` + value % 10)
			count++
			value /= 10
			if value == 0 {
				break
			}
		}
		for j := count - 1; j >= 0; j-- {
			text << digits[j]
		}
	}
	return text.bytestr(alloc)
}

// is_oid returns `true` if `e` is an OBJECT IDENTIFIER equal to dotted `oid`, like `1.2.840.113549`.
pub fn (e &Element) is_oid(oid string) bool {
	if e.tag != c_tag_oid {
		return false
	}
	arcs := decode_oid_arcs(e.content) or { return false }
	defer {
		arcs.free()
	}
	oid_arcs := parse_oid_arcs(oid) or { return false }
	defer {
		oid_arcs.free()
	}
	return arcs == oid_arcs
}

// string_value returns content of `e` decoded as a string type, in UTF-8.
// NOTE: T61String is decoded as Latin-1, BMPString as UTF-16 and UniversalString as UTF-32
pub fn (e &Element) string_value(a mem.Allocator) !string {
	alloc :: __pick_allocator(a, context.@allocator)
	match e.tag {
		c_tag_utf8_string, c_tag_numeric_string, c_tag_printable_string, c_tag_ia5_string, c_tag_visible_string {
			check_string_bytes(e.tag, &u8(e.content.data), e.content.len)!
			return e.content.bytestr(alloc)
		}
		c_tag_t61_string {
			runes := []rune{cap: e.content.len}
			defer {
				runes.free()
			}
			for b in e.content {
				runes << rune(b)
			}
			return runes.str(alloc)
		}
		c_tag_bmp_string {
			return decode_bmp(e.content, alloc)
		}
		c_tag_universal_string {
			return decode_universal(e.content, alloc)
		}
		else {
			return error('asn1: tag 0x${e.tag:x} is not a string type'@error)
		}
	}
}

// time_value returns content of `e` decoded as UTCTime or GeneralizedTime in UTC.
pub fn (e &Element) time_value() !time.Time {
	text :: e.content
	year := 0
	pos := 0
	if e.tag == c_tag_utc_time {
		if text.len != 13 {
			return error('asn1: UTCTime is not YYMMDDHHMMSSZ'@error)
		}
		year = decode_digits(text, 0, 2)!
		year += if year >= 50 { 1900 } else { 2000 }
		pos = 2
	} else if e.tag == c_tag_generalized_time {
		if text.len < 15 {
			return error('asn1: GeneralizedTime is not YYYYMMDDHHMMSS[.f]Z'@error)
		}
		year = decode_digits(text, 0, 4)!
		pos = 4
	} else {
		return error('asn1: tag 0x${e.tag:x} is not a time type'@error)
	}
	month :: decode_digits(text, pos, 2)!
	day :: decode_digits(text, pos + 2, 2)!
	hour :: decode_digits(text, pos + 4, 2)!
	minute :: decode_digits(text, pos + 6, 2)!
	second :: decode_digits(text, pos + 8, 2)!
	end := pos + 10
	nanosecond := 0
	if e.tag == c_tag_generalized_time && text[end] == `.` {
		// DER fractions have at least one digit and no trailing zeros
		digit_count :: text.len - end - 2
		if digit_count < 1 || digit_count > 9 || text[text.len - 2] == `0` {
			return error('asn1: GeneralizedTime has an invalid fraction of a second'@error)
		}
		nanosecond = decode_digits(text, end + 1, digit_count)!
		for _ in digit_count..9 {
			nanosecond *= 10
		}
		end += 1 + digit_count
	}
	if end != text.len - 1 || text[end] != `Z` {
		return error('asn1: time is not in UTC'@error)
	}
	if month < 1 || month > 12 || day < 1 || day > time.days_in_month(year, month) || hour > 23 || minute > 59
		|| second > 59 {
		return error('asn1: time has a field out of range'@error)
	}
	days :: time.days_from_civil(year, month, day)
	return time.unix_nanosecond(days * 86400 + i64(hour * 3600 + minute * 60 + second), nanosecond)
}

fn decode_digits(text []u8, pos int, count int) !int {
	value := 0
	for i in pos..pos + count {
		c :: text[i]
		if c < `0` || c > `9` {
			return error('asn1: time has a non digit'@error)
		}
		value = value * 10 + int(c - `0`)
	}
	return value
}

fn check_integer(content []u8) ! {
	if content.len == 0 {
		return error('asn1: INTEGER is empty'@error)
	}
	if content.len > 1 && ((content[0] == 0x00 && content[1] < 0x80) || (content[0] == 0xff && content[1] >= 0x80)) {
		return error('asn1: INTEGER is not minimally encoded'@error)
	}
}

fn check_unused_bits(bytes []u8, unused_bits int) ! {
	if unused_bits < 0 || unused_bits > 7 || (bytes.len == 0 && unused_bits != 0) {
		return error('asn1: BIT STRING has invalid unused bit count ${unused_bits}'@error)
	}
	if unused_bits > 0 && (bytes[bytes.len - 1] & u8((1 << unused_bits) - 1)) != 0 {
		return error('asn1: BIT STRING has non zero unused bits'@error)
	}
}

fn check_tag(tag u8) ! {
	if (tag & c_tag_number_mask) == c_tag_number_mask {
		return error('asn1: high tag numbers are not supported'@error)
	}
}

fn decode_oid_arcs(content []u8) ![]u64 {
	if content.len == 0 {
		return error('asn1: OBJECT IDENTIFIER is empty'@error)
	}
	arcs := []u64{cap: content.len + 1}
	value := u64(0)
	is_first := true
	for i, b in content {
		if value == 0 && b == 0x80 {
			arcs.free()
			return error('asn1: OBJECT IDENTIFIER arc is not minimally encoded'@error)
		}
		if value > (~u64(0) >> 7) {
			arcs.free()
			return error('asn1: OBJECT IDENTIFIER arc is too large'@error)
		}
		value = (value << 7) | u64(b & 0x7f)
		if (b & 0x80) != 0 {
			if i == content.len - 1 {
				arcs.free()
				return error('asn1: OBJECT IDENTIFIER is truncated'@error)
			}
			continue
		}
		if is_first {
			// first subidentifier is `40 * arc0 + arc1`, arc0 is 0, 1 or 2
			first :: if value < 40 { u64(0) } else if value < 80 { u64(1) } else { u64(2) }
			arcs << first
			arcs << (value - first * 40)
			is_first = false
		} else {
			arcs << value
		}
		value = 0
	}
	return arcs
}

fn parse_oid_arcs(oid string) ![]u64 {
	arcs := []u64{cap: 16}
	value := u64(0)
	has_digit := false
	for i in 0..int(oid.len) {
		c :: oid.at(i)
		if c == `.` && has_digit {
			arcs << value
			value = 0
			has_digit = false
		} else if c >= `0` && c <= `9` && value <= (~u64(0) - u64(c - `0`)) / 10 {
			value = value * 10 + u64(c - `0`)
			has_digit = true
		} else {
			arcs.free()
			return error('asn1: invalid OBJECT IDENTIFIER `${oid}`'@error)
		}
	}
	if has_digit {
		arcs << value
	}
	if !has_digit || arcs.len < 2 || arcs[0] > 2 || (arcs[0] < 2 && arcs[1] >= 40) || arcs[1] > ~u64(0) - 80 {
		arcs.free()
		return error('asn1: invalid OBJECT IDENTIFIER `${oid}`'@error)
	}
	return arcs
}

fn check_string_bytes(tag u8, data &u8, len int) ! {
	if tag == c_tag_utf8_string {
		if !validate.utf8_data(data, len) {
			return error('asn1: UTF8String is not valid UTF-8'@error)
		}
		return
	}
	for i in 0..len {
		if !is_string_byte(tag, data[i]) {
			return error('asn1: tag 0x${tag:x} string has an invalid character'@error)
		}
	}
}

fn is_string_byte(tag u8, b u8) bool {
	match tag {
		c_tag_numeric_string {
			return (b >= `0` && b <= `9`) || b == ` `
		}
		c_tag_printable_string {
			// `*` and `&` are not PrintableString characters, but common in certificates
			return (b >= `a` && b <= `z`) || (b >= `A` && b <= `Z`) || (b >= `'` && b <= `:`) || b == ` ` || b == `=` || b == `?` || b == `&`
		}
		c_tag_ia5_string {
			return b < 0x80
		}
		c_tag_visible_string {
			return b >= 0x20 && b < 0x7f
		}
		else {
			return false
		}
	}
}

fn decode_bmp(content []u8, alloc mem.Allocator) !string {
	if content.len % 2 != 0 {
		return error('asn1: BMPString has odd length'@error)
	}
	runes := []rune{cap: content.len / 2}
	defer {
		runes.free()
	}
	i := 0
	for i < content.len {
		unit :: rune(content[i]) << 8 | rune(content[i + 1])
		i += 2
		if unit < 0xd800 || unit >= 0xe000 {
			runes << unit
			continue
		}
		if unit >= 0xdc00 || i == content.len {
			return error('asn1: BMPString has an unpaired surrogate'@error)
		}
		low :: rune(content[i]) << 8 | rune(content[i + 1])
		if low < 0xdc00 || low >= 0xe000 {
			return error('asn1: BMPString has an unpaired surrogate'@error)
		}
		runes << (0x10000 + ((unit - 0xd800) << 10) + (low - 0xdc00))
		i += 2
	}
	return runes.str(alloc)
}

fn decode_universal(content []u8, alloc mem.Allocator) !string {
	if content.len % 4 != 0 {
		return error('asn1: UniversalString length is not a multiple of 4'@error)
	}
	runes := []rune{cap: content.len / 4}
	defer {
		runes.free()
	}
	for i := 0; i < content.len; i += 4 {
		code :: u32(content[i]) << 24 | u32(content[i + 1]) << 16 | u32(content[i + 2]) << 8 | u32(content[i + 3])
		if code > 0x10ffff || (code >= 0xd800 && code < 0xe000) {
			return error('asn1: UniversalString has an invalid character'@error)
		}
		runes << rune(code)
	}
	return runes.str(alloc)
}
