// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

struct EntityDecl {
	text        string // replacement text of internal entity
	is_external bool
	is_unparsed bool // `true` == external entity with `NDATA`
}

// AttributeDecl represents an attribute of a `<!ATTLIST ...>` declaration.
struct AttributeDecl {
	name         string
	value        string // default value
	has_default  bool
	is_tokenized bool // `true` == type is not `CDATA`
}

struct ExternalId {
	public_id string
	system_id string
}

// read_doctype reads current `<!DOCTYPE` including any declarations of internal subset.
fn (r &Reader) read_doctype() !Event {
	r.cur.pos += 9
	r.expect_space()!
	name := r.read_name()!
	has_space := r.cur.skip_space()
	rest_start := r.cur.pos
	if has_space && (r.cur.is_next('SYSTEM') || r.cur.is_next('PUBLIC')) {
		id := r.read_external_id(false)!
		r.public_id = id.public_id
		r.system_id = id.system_id
		r.has_external_declarations = true
		r.cur.skip_space()
	}
	if r.cur.is_next('[') {
		r.cur.pos++
		r.read_internal_subset()!
		r.cur.skip_space()
	}
	rest_end := r.cur.pos
	r.expect('>')!
	for rest_end > rest_start && is_space(r.cur.src[rest_end - 1]) {
		rest_end--
	}
	r.has_doctype = true
	return Event{
		kind: .doctype
		name: name
		text: view(r.cur.src, rest_start, rest_end)
	}
}

// read_external_id reads `SYSTEM "uri"` or `PUBLIC "id" "uri"`.
fn (r &Reader) read_external_id(is_system_optional bool) !ExternalId {
	id := ExternalId{}
	if r.cur.is_next('SYSTEM') {
		r.cur.pos += 6
		r.expect_space()!
		id.system_id = r.read_literal()!
		return id
	}
	r.expect('PUBLIC')!
	r.expect_space()!
	id_pos := r.cur.pos
	id.public_id = r.read_literal()!
	for i in 0..int(id.public_id.len) {
		c := id.public_id.str[i]
		if !(c == ` ` || c == `\n` || (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`) || is_public_id_symbol(c)) {
			return r.error_at('invalid character in public identifier', id_pos)
		}
	}
	has_space := r.cur.skip_space()
	quote := r.cur.peek()
	if quote == `"` || quote == `'` {
		if !has_space {
			return r.error_here('expected whitespace')
		}
		id.system_id = r.read_literal()!
	} else if !is_system_optional {
		return r.error_here('expected system identifier')
	}
	return id
}

fn is_public_id_symbol(c u8) bool {
	symbols :: '-\'()+,./:=?;!*#@$_%'
	for i in 0..int(symbols.len) {
		if symbols.str[i] == c {
			return true
		}
	}
	return false
}

// read_internal_subset reads declarations after `[` of a doctype up to, and including, `]`.
fn (r &Reader) read_internal_subset() ! {
	for {
		if r.cur.pos >= r.cur.len {
			if r.frames.len > 0 {
				r.pop_entity()!
				continue
			}
			return r.error_here('')
		}
		if r.cur.skip_space() {
			continue
		}
		c := r.cur.src[r.cur.pos]
		if c == `]` {
			if r.frames.len > 0 {
				return r.error_here('`]` in parameter entity')
			}
			r.cur.pos++
			return
		}
		if c == `%` {
			r.read_parameter_reference()!
		} else if r.cur.is_next('<!ENTITY') {
			r.read_entity_decl()!
		} else if r.cur.is_next('<!ATTLIST') {
			r.read_attribute_list_decl()!
		} else if r.cur.is_next('<!ELEMENT') {
			r.read_element_decl()!
		} else if r.cur.is_next('<!NOTATION') {
			r.read_notation_decl()!
		} else if r.cur.is_next('<!--') {
			r.read_comment()!
		} else if r.cur.is_next('<?') {
			r.read_processing_instruction()!
		} else {
			return r.error_here('expected markup declaration')
		}
	}
}

// read_parameter_reference continues reading the internal subset with replacement text of parameter entity referenced at current `%`.
fn (r &Reader) read_parameter_reference() ! {
	start := r.cur.pos
	r.cur.pos++
	name := r.read_name()!
	r.expect(';')!
	r.has_parameter_references = true
	if name !in r.parameter_entities {
		if r.has_external_declarations && r.standalone != .yes {
			r.skips_declarations = true
			return
		}
		return r.error_at('undeclared parameter entity `${name}`'@temp, start)
	}
	decl := r.parameter_entities[name]
	if decl.is_external {
		r.has_external_declarations = true
		if r.standalone != .yes {
			r.skips_declarations = true
		}
		return
	}
	r.push_entity(name, true, decl.text, start)!
}

fn (r &Reader) read_entity_decl() ! {
	r.cur.pos += 8
	r.expect_space()!
	is_parameter := false
	if r.cur.is_next('%') {
		r.cur.pos++
		r.expect_space()!
		is_parameter = true
	}
	name := r.read_name()!
	if r.is_namespace_aware && colon_index(name) >= 0 {
		return r.error_here('`:` in entity name')
	}
	r.expect_space()!
	decl := EntityDecl{}
	quote := r.cur.peek()
	if quote == `"` || quote == `'` {
		decl.text = r.read_entity_value()!
	} else {
		r.read_external_id(false)!
		decl.is_external = true
		if r.cur.skip_space() && r.cur.is_next('NDATA') {
			if is_parameter {
				return r.error_here('`NDATA` in parameter entity')
			}
			r.cur.pos += 5
			r.expect_space()!
			r.read_name()!
			decl.is_unparsed = true
		}
	}
	r.cur.skip_space()
	r.expect('>')!
	if r.skips_declarations {
		return
	}
	if is_parameter {
		if name !in r.parameter_entities {
			r.parameter_entities[name] = decl
		}
	} else if name !in r.entities {
		r.entities[name] = decl
	}
}

// read_entity_value returns the replacement text of the quoted entity value at current byte. Any character references are replaced.
fn (r &Reader) read_entity_value() !string {
	quote := r.cur.src[r.cur.pos]
	r.cur.pos++
	r.value_sb.clear()
	for {
		if r.cur.pos >= r.cur.len {
			return r.error_here('')
		}
		c := r.cur.src[r.cur.pos]
		if c == quote {
			r.cur.pos++
			break
		}
		if c == `%` {
			return r.error_here('parameter entity reference in entity value of internal subset')
		}
		if c == `&` {
			start := r.cur.pos
			if r.cur.is_next('&#') {
				code := r.cur.scan_char_ref() or { return r.error_at('invalid character reference', start) }
				r.value_sb.write_rune(code)
				continue
			}
			r.cur.scan_entity_ref() or { return r.error_at('invalid entity reference', start) }
			r.value_sb.write_ptr(r.cur.src + start, r.cur.pos - start)
			continue
		}
		r.value_sb.write_byte(c)
		r.cur.pos++
	}
	return r.value_sb.clone(r.names_arena.allocator())
}

fn (r &Reader) read_attribute_list_decl() ! {
	r.cur.pos += 9
	r.expect_space()!
	element := r.read_name()!
	for {
		has_space := r.cur.skip_space()
		if r.cur.is_next('>') {
			r.cur.pos++
			return
		}
		if !has_space {
			return r.error_here('expected whitespace or `>`')
		}
		decl := AttributeDecl{
			name: r.read_name()!
		}
		r.expect_space()!
		decl.is_tokenized = r.read_attribute_type()!
		r.expect_space()!
		if r.cur.is_next('#REQUIRED') {
			r.cur.pos += 9
		} else if r.cur.is_next('#IMPLIED') {
			r.cur.pos += 8
		} else {
			if r.cur.is_next('#FIXED') {
				r.cur.pos += 6
				r.expect_space()!
			}
			alloc := r.names_arena.allocator()
			value := r.read_attribute_value(alloc)!
			decl.value = if decl.is_tokenized { normalize_tokens(value, alloc) } else { value }
			decl.has_default = true
		}
		if !r.skips_declarations {
			r.add_attribute_decl(element, decl)
		}
	}
}

// add_attribute_decl adds `decl` to attributes of `element`, unless already declared.
fn (r &Reader) add_attribute_decl(element string, decl AttributeDecl) {
	if element !in r.attribute_decls {
		r.attribute_decls[element] = []AttributeDecl{@allocator: r.names_arena.allocator()}
	}
	for declared in r.attribute_decls[element] {
		if declared.name == decl.name {
			return
		}
	}
	r.attribute_decls[element] << decl
}

// read_attribute_type reads an attribute type and returns `true` if not `CDATA`.
fn (r &Reader) read_attribute_type() !bool {
	if r.cur.is_next('CDATA') {
		r.cur.pos += 5
		return false
	}
	types :: ['IDREFS', 'IDREF', 'ID', 'ENTITIES', 'ENTITY', 'NMTOKENS', 'NMTOKEN']
	for type_name in types {
		if r.cur.is_next(type_name) {
			r.cur.pos += int(type_name.len)
			return true
		}
	}
	is_notation := r.cur.is_next('NOTATION')
	if is_notation {
		r.cur.pos += 8
		r.expect_space()!
	}
	r.expect('(')!
	for {
		r.cur.skip_space()
		r.cur.scan_name(!is_notation) or { return r.error_here('expected name') }
		r.cur.skip_space()
		if r.cur.is_next(')') {
			r.cur.pos++
			return true
		}
		r.expect('|')!
	}
	return true
}

fn (r &Reader) read_element_decl() ! {
	r.cur.pos += 9
	r.expect_space()!
	r.read_name()!
	r.expect_space()!
	if r.cur.is_next('EMPTY') {
		r.cur.pos += 5
	} else if r.cur.is_next('ANY') {
		r.cur.pos += 3
	} else {
		r.expect('(')!
		r.cur.skip_space()
		if r.cur.is_next('#PCDATA') {
			r.read_mixed_content()!
		} else {
			r.read_content_particles(1)!
		}
	}
	r.cur.skip_space()
	r.expect('>')!
}

// read_mixed_content reads rest of `(#PCDATA | name ...)*` content model.
fn (r &Reader) read_mixed_content() ! {
	r.cur.pos += 7
	has_names := false
	for {
		r.cur.skip_space()
		if r.cur.is_next(')') {
			r.cur.pos++
			if r.cur.is_next('*') {
				r.cur.pos++
			} else if has_names {
				return r.error_here('expected `*`')
			}
			return
		}
		r.expect('|')!
		r.cur.skip_space()
		r.read_name()!
		has_names = true
	}
}

// read_content_particles reads rest of content model group after `(`.
fn (r &Reader) read_content_particles(depth int) ! {
	if depth > r.max_depth {
		return r.error_here('content model nested too deep')
	}
	separator := u8(0)
	for {
		r.cur.skip_space()
		if r.cur.is_next('(') {
			r.cur.pos++
			r.read_content_particles(depth + 1)!
		} else {
			r.read_name()!
			r.skip_occurrence()
		}
		r.cur.skip_space()
		c := r.cur.peek()
		if c == `)` {
			r.cur.pos++
			r.skip_occurrence()
			return
		}
		if (c != `|` && c != `,`) || (separator != 0 && c != separator) {
			return r.error_here('expected `)`, `|` or `,`')
		}
		separator = c
		r.cur.pos++
	}
}

fn (r &Reader) skip_occurrence() {
	c := r.cur.peek()
	if c == `?` || c == `*` || c == `+` {
		r.cur.pos++
	}
}

fn (r &Reader) read_notation_decl() ! {
	r.cur.pos += 10
	r.expect_space()!
	name := r.read_name()!
	if r.is_namespace_aware && colon_index(name) >= 0 {
		return r.error_here('`:` in notation name')
	}
	r.expect_space()!
	r.read_external_id(true)!
	r.cur.skip_space()
	r.expect('>')!
}
