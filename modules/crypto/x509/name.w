// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import encoding.asn1
$import encoding.hex

// Attribute is one attribute of a distinguished name, for example, `CN=example`.
pub struct Attribute {
	oid             string // attribute type in dotted form
	value           string // UTF-8 value, `#` and hex DER of `der` for a value that is not a string
	tag             u8 // ASN.1 type of value
	der             []u8 // DER of a value that is not a string
	in_previous_rdn bool // `true` if in same multi valued RDN as previous attribute
}

// Name is an X.501 distinguished name.
// NOTE: attributes are in DER order, which is reverse of text order
pub struct Name {
	attributes []Attribute
	allocator  mem.Allocator
}

// free frees attributes of `n`.
pub fn (n &Name) free() {
	for attribute in n.attributes {
		n.allocator.free(attribute.oid.str)
		n.allocator.free(attribute.value.str)
		attribute.der.free()
	}
	n.attributes.free()
}

// attribute_value returns value of first attribute `oid` of `n`, or `none`.
pub fn (n &Name) attribute_value(oid string) ?string {
	for attribute in n.attributes {
		if attribute.oid == oid {
			return attribute.value
		}
	}
	return none
}

// common_name returns `CN` value of `n`, or an empty string.
pub fn (n &Name) common_name() string {
	return n.attribute_value(c_oid_common_name) or { '' }
}

// str returns `n` as RFC 4514 text in the order `keytool` prints it: `CN=x, OU=y, O=z, L=a, ST=b, C=US`.
pub fn (n &Name) str(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	text := []u8{cap: 128}
	defer {
		text.free()
	}
	for i := n.attributes.len - 1; i >= 0; i-- {
		attribute :: n.attributes[i]
		if i != n.attributes.len - 1 {
			if n.attributes[i + 1].in_previous_rdn {
				text << `+`
			} else {
				text << `,`
				text << ` `
			}
		}
		key :: short_attribute_name(attribute.oid)
		append_string(&text, if key.len > 0 { key } else { attribute.oid })
		text << `=`
		if attribute.der.len > 0 {
			append_string(&text, attribute.value)
			continue
		}
		for j in 0..int(attribute.value.len) {
			c :: attribute.value.at(j)
			is_edge :: (j == 0 && (c == `#` || c == ` `)) || (j == int(attribute.value.len) - 1 && c == ` `)
			if is_edge || c == `,` || c == `+` || c == `"` || c == `\\` || c == `<` || c == `>` || c == `;` {
				text << `\\`
			}
			text << c
		}
	}
	return text.bytestr(alloc)
}

// parse_dn returns name of distinguished name text `dn`, like `keytool`'s `-dname "CN=,OU=,O=,L=,S=,C=US"`.
// Keys are `CN`, `OU`, `O`, `L`, `S`/`ST`, `C`, `E`/`EMAILADDRESS`, `STREET`, `DC` or a dotted OID.
pub fn parse_dn(dn string, a mem.Allocator) !Name {
	alloc :: __pick_allocator(a, context.@allocator)
	name := Name{
		attributes: []Attribute{@allocator: alloc}
		allocator:  alloc
	}
	name.parse_dn_text(dn) or {
		name.free()
		return err
	}

	// DER order is reverse of text order
	for i in 0..name.attributes.len {
		name.attributes[i].in_previous_rdn = i + 1 < name.attributes.len && name.attributes[i + 1].in_previous_rdn
	}
	name.attributes.reverse_in_place()
	return name
}

fn (n &Name) parse_dn_text(dn string) ! {
	key := []u8{}
	value := []u8{}
	defer {
		key.free()
		value.free()
	}
	is_value := false
	is_key_done := false
	is_hex := false
	in_previous_rdn := false

	kept_len := 0
	i := 0
	for i <= int(dn.len) {
		c :: if i < int(dn.len) { dn.at(i) } else { u8(0) }
		if i == int(dn.len) || c == `,` || c == `+` {
			if !is_value {
				if i == int(dn.len) && key.len == 0 && n.attributes.len == 0 {
					return
				}
				return error('x509: `${dn}` has an attribute without `=`'@error)
			}
			value.trim(kept_len)
			n.add_parsed(key, value, is_hex, in_previous_rdn)!
			key.clear()
			value.clear()
			is_value = false
			is_key_done = false
			is_hex = false
			in_previous_rdn = c == `+`
			kept_len = 0
			i++
			continue
		}
		if !is_value {
			if c == `=` {
				is_value = true
			} else if c == ` ` {
				is_key_done = key.len > 0
			} else if is_key_done {
				return error('x509: `${dn}` has a space in an attribute key'@error)
			} else {
				key << c
			}
			i++
			continue
		}
		if c == `\\` && i + 1 < int(dn.len) {
			if escaped := hex_pair_at(dn, i + 1) {
				value << escaped
				i += 3
			} else {
				value << dn.at(i + 1)
				i += 2
			}
			kept_len = value.len
			continue
		}
		if c == ` ` && value.len == 0 {
			i++
			continue
		}
		if c == `#` && value.len == 0 {
			is_hex = true
			i++
			continue
		}
		value << c
		if c != ` ` {
			kept_len = value.len
		}
		i++
	}
}

fn hex_pair_at(text string, i int) ?u8 {
	if i + 1 >= int(text.len) {
		return none
	}
	high :: hex_digit_value(text.at(i)) or { return none }
	low :: hex_digit_value(text.at(i + 1)) or { return none }
	return u8(high << 4 | low)
}

fn hex_digit_value(c u8) ?u8 {
	if c >= `0` && c <= `9` {
		return c - `0`
	}
	if c >= `a` && c <= `f` {
		return c - `a` + 10
	}
	if c >= `A` && c <= `F` {
		return c - `A` + 10
	}
	return none
}

fn (n &Name) add_parsed(key []u8, value []u8, is_hex bool, in_previous_rdn bool) ! {
	key_text := key.bytestr()
	defer {
		context.@allocator.free(key_text.str)
	}
	oid := oid_of_attribute_key(key_text.to_upper(context.temp_allocator))
	if oid.len == 0 {
		if key_text.len > 0 && key_text.at(0) >= `0` && key_text.at(0) <= `9` {
			oid = key_text
		} else {
			return error('x509: unknown attribute `${key_text}`'@error)
		}
	}
	if !is_hex {
		value_text :: value.bytestr(n.allocator)
		n.attributes << Attribute{
			oid:             oid.clone(n.allocator)
			value:           value_text
			tag:             string_tag_of(oid, value_text)
			in_previous_rdn: in_previous_rdn
		}
		return
	}
	hex_text := value.bytestr()
	defer {
		context.@allocator.free(hex_text.str)
	}
	der := hex.decode(hex_text, n.allocator) or { return error('x509: attribute `${key_text}` has invalid hex'@error) }
	n.add_der_value(oid.clone(n.allocator), der, in_previous_rdn) or {
		der.free()
		return err
	}
}

// add_der_value adds attribute `oid` with DER value `der`, taking ownership of both.
fn (n &Name) add_der_value(oid string, der []u8, in_previous_rdn bool) ! {
	reader := asn1.make_reader(der)
	element := reader.read_element() or {
		n.allocator.free(oid.str)
		return error('x509: attribute ${oid} has an invalid DER value: ${err.msg()}'@error)
	}
	if !reader.is_empty() {
		n.allocator.free(oid.str)
		return error('x509: attribute ${oid} has trailing data after its DER value'@error)
	}
	hex_text := hex.encode(der)
	defer {
		context.@allocator.free(hex_text.str)
	}
	n.attributes << Attribute{
		oid:             oid
		value:           '#${hex_text}'@(n.allocator)
		tag:             element.tag
		der:             der
		in_previous_rdn: in_previous_rdn
	}
}

fn string_tag_of(oid string, value string) u8 {
	if oid == c_oid_email_address || oid == c_oid_domain_component {
		return asn1.c_tag_ia5_string
	}
	for i in 0..int(value.len) {
		if !is_printable_string_char(value.at(i)) {
			return asn1.c_tag_utf8_string
		}
	}
	return asn1.c_tag_printable_string
}

fn is_printable_string_char(c u8) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`) || c == ` ` || c == `'` || c == `(` || c == `)` || c == `+` || c == `,` || c == `-` || c == `.` || c == `/` || c == `:` || c == `=` || c == `?`
}

fn oid_of_attribute_key(key string) string {
	return match key {
		'CN' { c_oid_common_name }
		'OU' { c_oid_organizational_unit }
		'O' { c_oid_organization }
		'L' { c_oid_locality }
		'S', 'ST' { c_oid_state }
		'C' { c_oid_country }
		'E', 'EMAILADDRESS' { c_oid_email_address }
		'STREET' { c_oid_street }
		'DC' { c_oid_domain_component }
		else { '' }
	}
}

fn short_attribute_name(oid string) string {
	return match oid {
		c_oid_common_name { 'CN' }
		c_oid_organizational_unit { 'OU' }
		c_oid_organization { 'O' }
		c_oid_locality { 'L' }
		c_oid_state { 'ST' }
		c_oid_country { 'C' }
		c_oid_email_address { 'EMAILADDRESS' }
		c_oid_street { 'STREET' }
		c_oid_domain_component { 'DC' }
		else { '' }
	}
}

// parse_name returns name of DER `Name` element `element`.
pub fn parse_name(element &asn1.Element, a mem.Allocator) !Name {
	alloc :: __pick_allocator(a, context.@allocator)
	if element.tag != asn1.c_tag_sequence {
		return error('x509: Name is not a SEQUENCE'@error)
	}
	name := Name{
		attributes: []Attribute{@allocator: alloc}
		allocator:  alloc
	}
	name.read_rdns(element) or {
		name.free()
		return err
	}
	return name
}

fn (n &Name) read_rdns(element &asn1.Element) ! {
	rdns := element.reader()
	for !rdns.is_empty() {
		rdn := rdns.read_set()!
		if rdn.is_empty() {
			return error('x509: Name has an empty RDN'@error)
		}
		in_previous_rdn := false
		for !rdn.is_empty() {
			pair := rdn.read_sequence()!
			oid := pair.read_oid(n.allocator)!
			value_element := pair.read_element() or {
				n.allocator.free(oid.str)
				return err
			}
			pair.check_empty() or {
				n.allocator.free(oid.str)
				return err
			}
			is_string := true
			value := value_element.string_value(n.allocator) or {
				is_string = false
				''
			}
			if is_string {
				n.attributes << Attribute{
					oid:             oid
					value:           value
					tag:             value_element.tag
					in_previous_rdn: in_previous_rdn
				}
			} else {
				n.add_der_value(oid, value_element.raw.clone(n.allocator), in_previous_rdn)!
			}
			in_previous_rdn = true
		}
	}
}

// write_name writes `n` as DER `Name` to `w`.
pub fn write_name(w &asn1.Writer, n &Name) ! {
	w.begin_sequence()
	for i, attribute in n.attributes {
		if !attribute.in_previous_rdn {
			w.begin_set()
		}
		w.begin_sequence()
		w.write_oid(attribute.oid)!
		if attribute.der.len > 0 {
			w.write_raw(attribute.der)
		} else {
			w.write_string(attribute.tag, attribute.value)!
		}
		w.end()!
		if i + 1 == n.attributes.len || !n.attributes[i + 1].in_previous_rdn {
			w.end_set_of()!
		}
	}
	w.end()!
}

// marshal_name returns DER `Name` of `n`.
pub fn marshal_name(n &Name, a mem.Allocator) ![]u8 {
	w := asn1.make_writer()
	defer {
		w.free()
	}
	write_name(&w, n)!
	return w.clone_bytes(a)!
}

fn append_string(out &[]u8, text string) {
	for i in 0..int(text.len) {
		out << text.at(i)
	}
}
