// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import strings

c_xml_namespace :: 'http://www.w3.org/XML/1998/namespace' // `xml` namespace prefix
c_xmlns_namespace :: 'http://www.w3.org/2000/xmlns/' // `xmlns` attributes namespace

pub enum EventKind {
	start_element
	end_element
	text
	cdata
	comment
	processing_instruction
	doctype
	end_document
}

pub struct Event {
	kind       EventKind
	name       string // name of element
	namespace  string // namespace URI of element, or `''`
	text       string // text content of CDATA, comments, instruction data, etc.
	attributes []Attribute
}

@[params]
pub struct ReaderConfig {
	namespaces    bool = true // `true` == resolve namespace prefixes
	max_depth     int = 1000 // max level of elements
	max_expansion int = 16777216
	allocator     mem.Allocator
}

struct Cursor {
	src &u8
	len int
	pos int
}

struct Frame {
	cursor       Cursor
	entity       string
	is_parameter bool
	depth        int
}

struct Binding {
	prefix    string
	namespace string
}

// Reader reads XML text as a sequence of events.
// NOTE: Reader does NOT load external entities and/or external doctype subsets
pub struct Reader {
	version                   string
	encoding                  string
	standalone                Standalone
	public_id                 string
	system_id                 string
	cur                       Cursor
	frames                    []Frame
	entity                    string
	is_parameter              bool
	entity_depth              int
	input                     InputText
	allocator                 mem.Allocator
	names_arena               &mem.Arena
	event_arena               &mem.Arena
	has_event_values          bool
	text_sb                   strings.Builder
	value_sb                  strings.Builder
	attributes                []Attribute
	open_names                []string
	open_namespaces           []string
	binding_starts            []int
	bindings                  []Binding
	value_entities            []string
	entities                  #[string]EntityDecl
	parameter_entities        #[string]EntityDecl
	attribute_decls           #[string][]AttributeDecl
	depth                     int
	open_tag_index            int
	max_depth                 int
	max_expansion             int
	expansion                 int
	is_namespace_aware        bool
	has_root                  bool
	has_doctype               bool
	has_pending_end           bool
	has_external_declarations bool
	has_parameter_references  bool
	skips_declarations        bool
}

// new_reader returns a new heap allocated `Reader`, ready to read XML `text`.
// NOTE: `text` *must stay valid* until the reader is freed
pub fn new_reader(text string, config ReaderConfig) !&Reader {
	alloc := __pick_allocator(config.allocator, context.@allocator)
	input := decode_input(text, alloc)!
	names_arena := new_arena(alloc, 'xml-names')
	event_arena := new_arena(alloc, 'xml-event')
	names_alloc := names_arena.allocator()
	r := &Reader{
		cur:                Cursor{
			src: input.text.str
			len: int(input.text.len)
		}
		frames:             []Frame{@allocator: alloc}
		input:              input
		allocator:          alloc
		names_arena:        names_arena
		event_arena:        event_arena
		text_sb:            strings.new_builder(256, alloc)
		value_sb:           strings.new_builder(256, alloc)
		attributes:         []Attribute{@allocator: alloc}
		open_names:         []string{@allocator: alloc}
		open_namespaces:    []string{@allocator: alloc}
		binding_starts:     []int{@allocator: alloc}
		bindings:           []Binding{@allocator: alloc}
		value_entities:     []string{@allocator: alloc}
		entities:           #[string]EntityDecl{@allocator: names_alloc}
		parameter_entities: #[string]EntityDecl{@allocator: names_alloc}
		attribute_decls:    #[string][]AttributeDecl{@allocator: names_alloc}
		max_depth:          config.max_depth
		max_expansion:      config.max_expansion
		is_namespace_aware: config.namespaces
		@allocator:         alloc
	}
	r.read_declaration() or {
		r.free()
		return err
	}
	return r
}

fn new_arena(a mem.Allocator, label string) &mem.Arena {
	arena := mem.new.<mem.Arena>(a)
	*arena = mem.make_arena(cap: 4096, grow: true, allocator: a, label: label)
	return arena
}

// free frees memory used by the reader.
pub fn (r &Reader) free() {
	alloc := r.allocator
	r.names_arena.free()
	alloc.free(r.names_arena)
	r.event_arena.free()
	alloc.free(r.event_arena)
	r.text_sb.free()
	r.value_sb.free()
	r.frames.free()
	r.attributes.free()
	r.open_names.free()
	r.open_namespaces.free()
	r.binding_starts.free()
	r.bindings.free()
	r.value_entities.free()
	if r.input.is_owned {
		alloc.free(r.input.text.str)
	}
	alloc.free(r)
}

fn (r &Reader) error_at(msg string, pos int) IError {
	if r.frames.len == 0 {
		return location_error(msg, r.cur.src, pos)
	}
	frame := r.frames[0]
	return location_error('${msg} in entity `${r.entity}`'@temp, frame.cursor.src, frame.cursor.pos)
}

fn (r &Reader) error_here(msg string) IError {
	if r.cur.pos >= r.cur.len {
		return r.error_at('unexpected end of text', r.cur.pos)
	}
	return r.error_at(msg, r.cur.pos)
}

fn (c &Cursor) is_next(s string) bool {
	return has_bytes_at(c.src, c.len, c.pos, s)
}

fn (c &Cursor) peek() u8 {
	if c.pos >= c.len {
		return 0
	}
	return c.src[c.pos]
}

// skip_space skips whitespace and returns `true` if there was any.
fn (c &Cursor) skip_space() bool {
	start := c.pos
	for c.pos < c.len && is_space(c.src[c.pos]) {
		c.pos++
	}
	return c.pos > start
}

// scan_name returns the name at the current byte, or `none`.
fn (c &Cursor) scan_name(is_token bool) ?string {
	length := name_length(c.src, c.len, c.pos, is_token)
	if length == 0 {
		return none
	}
	c.pos += length
	return view(c.src, c.pos - length, c.pos)
}

// scan_char_ref returns the character of the reference at current `&#`, or `none`.
fn (c &Cursor) scan_char_ref() ?rune {
	c.pos += 2
	base := u32(10)
	if c.pos < c.len && c.src[c.pos] == `x` {
		base = 16
		c.pos++
	}
	code := u32(0)
	digit_count := 0
	for c.pos < c.len && c.src[c.pos] != `;` {
		digit := c.src[c.pos]
		value := u32(0)
		if digit >= `0` && digit <= `9` {
			value = u32(digit - `0`)
		} else if base == 16 && digit >= `a` && digit <= `f` {
			value = u32(digit - `a`) + 10
		} else if base == 16 && digit >= `A` && digit <= `F` {
			value = u32(digit - `A`) + 10
		} else {
			return none
		}
		code = code * base + value
		if code > 0x10FFFF {
			return none
		}
		digit_count++
		c.pos++
	}
	if c.pos >= c.len || digit_count == 0 || !is_char(code) {
		return none
	}
	c.pos++
	return rune(code)
}

// scan_entity_ref returns name of the entity reference at current `&`, or `none`.
fn (c &Cursor) scan_entity_ref() ?string {
	c.pos++
	name := c.scan_name(false)?
	if c.pos >= c.len || c.src[c.pos] != `;` {
		return none
	}
	c.pos++
	return name
}

fn predefined_entity(name string) ?u8 {
	if name == 'lt' {
		return `<`
	}
	if name == 'gt' {
		return `>`
	}
	if name == 'amp' {
		return `&`
	}
	if name == 'apos' {
		return `'`
	}
	if name == 'quot' {
		return `"`
	}
	return none
}

fn (r &Reader) expect(s string) ! {
	if !r.cur.is_next(s) {
		return r.error_here('expected `${s}`'@temp)
	}
	r.cur.pos += int(s.len)
}

fn (r &Reader) expect_space() ! {
	if !r.cur.skip_space() {
		return r.error_here('expected whitespace')
	}
}

fn (r &Reader) read_name() !string {
	return r.cur.scan_name(false) or { return r.error_here('expected name') }
}

fn (r &Reader) read_literal() !string {
	quote := r.cur.peek()
	if quote != `"` && quote != `'` {
		return r.error_here('expected `"` or `\'`')
	}
	start := r.cur.pos + 1
	for end := start; end < r.cur.len; end++ {
		if r.cur.src[end] == quote {
			r.cur.pos = end + 1
			return view(r.cur.src, start, end)
		}
	}
	return r.error_at('quoted text has no end', r.cur.pos)
}

// read_declaration reads any XML declaration if the read/internal text has one.
fn (r &Reader) read_declaration() ! {
	if !r.cur.is_next('<?xml') || r.cur.len < 6 || !is_space(r.cur.src[5]) {
		return
	}
	r.cur.pos += 5
	r.expect_space()!
	r.expect('version')!
	r.version = r.read_declaration_value()!
	if r.version.len < 3 || !r.version.starts_with('1.') {
		return r.error_here('unsupported XML version')
	}
	for i in 2..int(r.version.len) {
		if r.version.str[i] < `0` || r.version.str[i] > `9` {
			return r.error_here('invalid XML version')
		}
	}
	has_space := r.cur.skip_space()
	if has_space && r.cur.is_next('encoding') {
		r.cur.pos += 8
		r.encoding = r.read_declaration_value()!
		first := r.encoding.str[0]
		if !((first >= `a` && first <= `z`) || (first >= `A` && first <= `Z`)) {
			return r.error_here('invalid encoding name')
		}
		for i in 1..int(r.encoding.len) {
			c := r.encoding.str[i]
			if !((c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`) || c == `.` || c == `_` || c == `-`) {
				return r.error_here('invalid encoding name')
			}
		}
		is_utf16_name := equals_ignore_case(r.encoding, 'utf-16') || equals_ignore_case(r.encoding, 'utf-16le') || equals_ignore_case(r.encoding, 'utf-16be')
		if is_utf16_name != r.input.is_utf16 {
			return r.error_here('encoding does not match the text')
		}
		has_space = r.cur.skip_space()
	}
	if has_space && r.cur.is_next('standalone') {
		r.cur.pos += 10
		value := r.read_declaration_value()!
		if value == 'yes' {
			r.standalone = .yes
		} else if value == 'no' {
			r.standalone = .no
		} else {
			return r.error_here('standalone is not `yes` or `no`')
		}
		r.cur.skip_space()
	}
	r.expect('?>')!
}

fn (r &Reader) read_declaration_value() !string {
	r.cur.skip_space()
	r.expect('=')!
	r.cur.skip_space()
	value := r.read_literal()!
	if value.len == 0 {
		return r.error_here('empty value in XML declaration')
	}
	return value
}

// next returns the next event of the parsed text.
pub fn (r &Reader) next() !Event {
	if r.has_event_values {
		r.event_arena.reset()
		r.has_event_values = false
	}
	r.attributes.trim(0)
	if r.has_pending_end {
		r.has_pending_end = false
		return r.end_element()
	}
	for {
		if r.cur.pos >= r.cur.len {
			if r.frames.len > 0 {
				r.pop_entity()!
				continue
			}
			if r.depth > 0 {
				return r.error_at('element `${r.open_names[r.open_names.len - 1]}` has no close tag'@temp, r.cur.pos)
			}
			if !r.has_root {
				return r.error_at('expected root element', r.cur.pos)
			}
			return Event{
				kind: .end_document
			}
		}
		c := r.cur.src[r.cur.pos]
		if r.depth == 0 {
			if is_space(c) {
				r.cur.pos++
				continue
			}
			if c != `<` {
				return r.error_here(if r.has_root { 'text after root element' } else { 'expected root element' })
			}
			return r.read_markup()
		}
		if c == `<` {
			return r.read_markup()
		}
		event := r.read_text()!
		if event.text.len > 0 {
			return event
		}
	}
	return error('unreachable')
}

// read_text returns text at current byte with any references replaced.
fn (r &Reader) read_text() !Event {
	start := r.cur.pos
	is_decoded := false
	r.text_sb.clear()
	for {
		for r.cur.pos < r.cur.len {
			c := r.cur.src[r.cur.pos]
			if c == `<` || c == `&` || c == `]` {
				break
			}
			r.cur.pos++
		}
		at_end := r.cur.pos >= r.cur.len
		if !at_end && r.cur.src[r.cur.pos] == `]` {
			if r.cur.is_next(']]>') {
				return r.error_here('`]]>` in text')
			}
			r.cur.pos++
			continue
		}
		if (!at_end && r.cur.src[r.cur.pos] == `<`) || (at_end && r.frames.len == 0) {
			break
		}

		is_decoded = true
		r.text_sb.write_ptr(r.cur.src + start, r.cur.pos - start)
		if at_end {
			r.pop_entity()!
		} else {
			r.read_content_reference()!
		}
		start = r.cur.pos
	}
	if !is_decoded {
		return Event{
			kind: .text
			text: view(r.cur.src, start, r.cur.pos)
		}
	}
	r.text_sb.write_ptr(r.cur.src + start, r.cur.pos - start)
	return Event{
		kind: .text
		text: r.text_sb.str_view()
	}
}

fn (r &Reader) read_content_reference() ! {
	start := r.cur.pos
	if r.cur.is_next('&#') {
		code := r.cur.scan_char_ref() or { return r.error_at('invalid character reference', start) }
		r.text_sb.write_rune(code)
		return
	}
	name := r.cur.scan_entity_ref() or { return r.error_at('invalid entity reference', start) }
	if character := predefined_entity(name) {
		r.text_sb.write_byte(character)
		return
	}
	if name !in r.entities && r.can_skip_undeclared() {
		return
	}
	decl := r.find_entity(name, start)!
	r.push_entity(name, false, decl.text, start)!
}

fn (r &Reader) can_skip_undeclared() bool {
	return r.standalone != .yes && (r.has_external_declarations || r.has_parameter_references)
}

fn (r &Reader) find_entity(name string, start int) !EntityDecl {
	if name !in r.entities {
		return r.error_at('undeclared entity `${name}`'@temp, start)
	}
	decl := r.entities[name]
	if decl.is_unparsed {
		return r.error_at('reference to unparsed entity `${name}`'@temp, start)
	}
	if decl.is_external {
		return r.error_at('external entity `${name}` is not loaded'@temp, start)
	}
	return decl
}

fn (r &Reader) push_entity(name string, is_parameter bool, text string, start int) ! {
	if r.entity == name && r.is_parameter == is_parameter {
		return r.error_at('recursive entity `${name}`'@temp, start)
	}
	for frame in r.frames {
		if frame.entity == name && frame.is_parameter == is_parameter {
			return r.error_at('recursive entity `${name}`'@temp, start)
		}
	}
	r.count_expansion(text, start)!
	r.frames << Frame{
		cursor:       r.cur
		entity:       r.entity
		is_parameter: r.is_parameter
		depth:        r.entity_depth
	}
	r.cur = Cursor{
		src: text.str
		len: int(text.len)
	}
	r.entity = name
	r.is_parameter = is_parameter
	r.entity_depth = r.depth
}

fn (r &Reader) count_expansion(text string, start int) ! {
	r.expansion += int(text.len) + 1
	if r.expansion > r.max_expansion {
		return r.error_at('entities expand to more than ${r.max_expansion} bytes'@temp, start)
	}
}

fn (r &Reader) pop_entity() ! {
	if !r.is_parameter && r.depth != r.entity_depth {
		return r.error_at('element `${r.open_names[r.open_names.len - 1]}` has no close tag'@temp, r.cur.pos)
	}
	frame := r.frames[r.frames.len - 1]
	r.frames.trim(r.frames.len - 1)
	r.cur = frame.cursor
	r.entity = frame.entity
	r.is_parameter = frame.is_parameter
	r.entity_depth = frame.depth
}

fn (r &Reader) read_markup() !Event {
	if r.cur.is_next('</') {
		if r.depth == 0 {
			return r.error_here('close tag outside root element')
		}
		return r.read_close_tag()
	}
	if r.cur.is_next('<!--') {
		return r.read_comment()
	}
	if r.cur.is_next('<?') {
		return r.read_processing_instruction()
	}
	if r.cur.is_next('<![CDATA[') {
		if r.depth == 0 {
			return r.error_here('CDATA section outside root element')
		}
		return r.read_cdata()
	}
	if r.cur.is_next('<!DOCTYPE') {
		if r.depth > 0 || r.has_root || r.has_doctype {
			return r.error_here('unexpected doctype')
		}
		return r.read_doctype()
	}
	if r.cur.is_next('<!') {
		return r.error_here('unexpected `<!`')
	}
	if r.depth == 0 && r.has_root {
		return r.error_here('element after root element')
	}
	return r.read_open_tag()
}

fn (r &Reader) read_comment() !Event {
	start := r.cur.pos
	r.cur.pos += 4
	text_start := r.cur.pos
	for r.cur.pos < r.cur.len {
		if r.cur.src[r.cur.pos] == `-` && r.cur.is_next('--') {
			if !r.cur.is_next('-->') {
				return r.error_here('`--` in comment')
			}
			text := view(r.cur.src, text_start, r.cur.pos)
			r.cur.pos += 3
			return Event{
				kind: .comment
				text: text
			}
		}
		r.cur.pos++
	}
	return r.error_at('comment has no `-->`', start)
}

fn (r &Reader) read_processing_instruction() !Event {
	start := r.cur.pos
	r.cur.pos += 2
	target := r.read_name()!
	if equals_ignore_case(target, 'xml') {
		return r.error_at('XML declaration is not at the start or target `${target}` is reserved'@temp, start)
	}
	if r.is_namespace_aware && colon_index(target) >= 0 {
		return r.error_at('`:` in processing instruction target', start)
	}
	if r.cur.is_next('?>') {
		r.cur.pos += 2
		return Event{
			kind: .processing_instruction
			name: target
		}
	}
	r.expect_space()!
	data_start := r.cur.pos
	for r.cur.pos < r.cur.len {
		if r.cur.src[r.cur.pos] == `?` && r.cur.is_next('?>') {
			data := view(r.cur.src, data_start, r.cur.pos)
			r.cur.pos += 2
			return Event{
				kind: .processing_instruction
				name: target
				text: data
			}
		}
		r.cur.pos++
	}
	return r.error_at('processing instruction has no `?>`', start)
}

fn (r &Reader) read_cdata() !Event {
	start := r.cur.pos
	r.cur.pos += 9
	text_start := r.cur.pos
	for r.cur.pos < r.cur.len {
		if r.cur.src[r.cur.pos] == `]` && r.cur.is_next(']]>') {
			text := view(r.cur.src, text_start, r.cur.pos)
			r.cur.pos += 3
			return Event{
				kind: .cdata
				text: text
			}
		}
		r.cur.pos++
	}
	return r.error_at('CDATA section has no `]]>`', start)
}

fn (r &Reader) read_open_tag() !Event {
	r.open_tag_index = r.cur.pos
	r.cur.pos++
	name := r.read_name()!
	is_empty := false
	for {
		has_space := r.cur.skip_space()
		if r.cur.is_next('/>') {
			r.cur.pos += 2
			is_empty = true
			break
		}
		if r.cur.is_next('>') {
			r.cur.pos++
			break
		}
		if !has_space {
			return r.error_here('expected whitespace, `>` or `/>`')
		}
		attribute_pos := r.cur.pos
		attribute_name := r.read_name()!
		for attribute in r.attributes {
			if attribute.name == attribute_name {
				return r.error_at('duplicate attribute `${attribute_name}`'@temp, attribute_pos)
			}
		}
		r.cur.skip_space()
		r.expect('=')!
		r.cur.skip_space()
		value := r.read_attribute_value(r.event_arena.allocator())!
		r.attributes << Attribute{
			name:  attribute_name
			value: value
		}
	}
	if r.attribute_decls.len > 0 {
		r.apply_attribute_decls(name)
	}
	namespace := ''
	if r.is_namespace_aware {
		namespace = r.resolve_namespaces(name)!
	}
	if r.depth >= r.max_depth {
		return r.error_here('elements nested too deep')
	}
	r.has_root = true
	r.depth++
	r.open_names << name
	r.open_namespaces << namespace
	r.has_pending_end = is_empty
	return Event{
		kind:       .start_element
		name:       name
		namespace:  namespace
		attributes: r.attributes
	}
}

fn (r &Reader) read_close_tag() !Event {
	if r.frames.len > 0 && r.depth == r.entity_depth {
		return r.error_here('close tag of an element outside the entity')
	}
	r.cur.pos += 2
	end_pos := r.cur.pos
	name := r.read_name()!
	expected := r.open_names[r.open_names.len - 1]
	if name != expected {
		return r.error_at('close tag `${name}` does not match `${expected}`'@temp, end_pos)
	}
	r.cur.skip_space()
	r.expect('>')!
	return r.end_element()
}

fn (r &Reader) end_element() Event {
	last := r.open_names.len - 1
	name := r.open_names[last]
	namespace := r.open_namespaces[last]
	r.open_names.trim(last)
	r.open_namespaces.trim(last)
	if r.is_namespace_aware {
		r.bindings.trim(r.binding_starts[last])
		r.binding_starts.trim(last)
	}
	r.depth--
	return Event{
		kind:      .end_element
		name:      name
		namespace: namespace
	}
}

fn (r &Reader) read_attribute_value(a mem.Allocator) !string {
	quote := r.cur.peek()
	if quote != `"` && quote != `'` {
		return r.error_here('expected `"` or `\'`')
	}
	r.cur.pos++
	start := r.cur.pos
	for r.cur.pos < r.cur.len {
		c := r.cur.src[r.cur.pos]
		if c == quote {
			r.cur.pos++
			return view(r.cur.src, start, r.cur.pos - 1)
		}
		if c == `&` || c == `<` || c == `\n` || c == `\t` {
			break
		}
		r.cur.pos++
	}
	r.value_sb.clear()
	r.value_sb.write_ptr(r.cur.src + start, r.cur.pos - start)
	r.value_entities.trim(0)
	for {
		if r.cur.pos >= r.cur.len {
			return r.error_here('')
		}
		c := r.cur.src[r.cur.pos]
		if c == quote {
			r.cur.pos++
			break
		}
		if c == `<` {
			return r.error_here('`<` in attribute value')
		}
		if c == `&` {
			r.read_attribute_reference()!
			continue
		}
		r.value_sb.write_byte(if is_space(c) { u8(` `) } else { c })
		r.cur.pos++
	}
	r.has_event_values = true
	return r.value_sb.clone(a)
}

fn (r &Reader) read_attribute_reference() ! {
	start := r.cur.pos
	if r.cur.is_next('&#') {
		code := r.cur.scan_char_ref() or { return r.error_at('invalid character reference', start) }
		r.value_sb.write_rune(code)
		return
	}
	name := r.cur.scan_entity_ref() or { return r.error_at('invalid entity reference', start) }
	r.add_entity_value(name, start)!
}

fn (r &Reader) add_entity_value(name string, start int) ! {
	if character := predefined_entity(name) {
		r.value_sb.write_byte(character)
		return
	}
	if name !in r.entities && r.can_skip_undeclared() {
		return
	}
	decl := r.find_entity(name, start)!
	if name in r.value_entities {
		return r.error_at('recursive entity `${name}`'@temp, start)
	}
	r.count_expansion(decl.text, start)!
	r.value_entities << name
	cursor := Cursor{
		src: decl.text.str
		len: int(decl.text.len)
	}
	for cursor.pos < cursor.len {
		c := cursor.src[cursor.pos]
		if c == `<` {
			return r.error_at('`<` in value of entity `${name}`'@temp, start)
		}
		if c == `&` {
			if cursor.is_next('&#') {
				code := cursor.scan_char_ref() or { return r.error_at('invalid character reference', start) }
				r.value_sb.write_rune(code)
				continue
			}
			ref_name := cursor.scan_entity_ref() or { return r.error_at('invalid entity reference', start) }
			r.add_entity_value(ref_name, start)!
			continue
		}
		r.value_sb.write_byte(if is_space(c) { u8(` `) } else { c })
		cursor.pos++
	}
	r.value_entities.trim(r.value_entities.len - 1)
}

fn (r &Reader) apply_attribute_decls(name string) {
	if name !in r.attribute_decls {
		return
	}
	for decl in r.attribute_decls[name] {
		index := -1
		for i in 0..r.attributes.len {
			if r.attributes[i].name == decl.name {
				index = i
				break
			}
		}
		if index >= 0 {
			if decl.is_tokenized {
				r.attributes[index].value = normalize_tokens(r.attributes[index].value, r.event_arena.allocator())
				r.has_event_values = true
			}
		} else if decl.has_default {
			r.attributes << Attribute{
				name:  decl.name
				value: decl.value
			}
		}
	}
}

// normalize_tokens returns `value` without leading, trailing spaces and single spaces between tokens.
fn normalize_tokens(value string, a mem.Allocator) string {
	sb := strings.new_builder(int(value.len), a)
	for i in 0..int(value.len) {
		c := value.str[i]
		if c != ` ` {
			sb.write_byte(c)
		} else if sb.len > 0 && i + 1 < int(value.len) && value.str[i + 1] != ` ` {
			sb.write_byte(c)
		}
	}
	normalized := sb.clone(a)
	sb.free()
	return normalized
}

fn (r &Reader) resolve_namespaces(name string) !string {
	r.binding_starts << r.bindings.len
	for i in 0..r.attributes.len {
		attribute := r.attributes[i]
		is_default := attribute.name == 'xmlns'
		if !is_default && !attribute.name.starts_with('xmlns:') {
			continue
		}
		prefix_name := if is_default { '' } else { view(attribute.name.str, 6, int(attribute.name.len)) }
		uri := attribute.value
		if !is_default && (colon_index(prefix_name) >= 0 || !is_valid_name(prefix_name)) {
			return r.error_at('invalid namespace prefix `${prefix_name}`'@temp, r.open_tag_index)
		}
		if prefix_name == 'xmlns' || (prefix_name == 'xml' && uri != c_xml_namespace)
			|| (prefix_name != 'xml' && (uri == c_xml_namespace || uri == c_xmlns_namespace)) {
			return r.error_at('reserved namespace prefix or URI in `${attribute.name}`'@temp, r.open_tag_index)
		}
		if !is_default && uri.len == 0 {
			return r.error_at('empty namespace URI of prefix `${prefix_name}`'@temp, r.open_tag_index)
		}
		r.bindings << Binding{
			prefix:    prefix_name
			namespace: clone_string(uri, r.names_arena.allocator())
		}
		r.attributes[i].namespace = c_xmlns_namespace
	}
	namespace := r.namespace_of(name, true)!
	for i in 0..r.attributes.len {
		if r.attributes[i].namespace.len == 0 {
			r.attributes[i].namespace = r.namespace_of(r.attributes[i].name, false)!
		}
	}
	for i in 0..r.attributes.len {
		for j in 0..i {
			if r.attributes[i].namespace.len > 0 && r.attributes[i].namespace == r.attributes[j].namespace
				&& local_name(r.attributes[i].name) == local_name(r.attributes[j].name) {
				return r.error_at('duplicate attribute `${r.attributes[i].name}`'@temp, r.open_tag_index)
			}
		}
	}
	return namespace
}

fn (r &Reader) namespace_of(name string, is_element bool) !string {
	colon := colon_index(name)
	if colon < 0 {
		if !is_element {
			return ''
		}
		return r.find_namespace('') or { '' }
	}
	local := view(name.str, colon + 1, int(name.len))
	if colon == 0 || colon_index(local) >= 0 || !is_valid_name(local) {
		return r.error_at('invalid name `${name}` with prefix'@temp, r.open_tag_index)
	}
	prefix_name := view(name.str, 0, colon)
	if prefix_name == 'xml' {
		return c_xml_namespace
	}
	if prefix_name == 'xmlns' {
		return r.error_at('reserved prefix `xmlns` in `${name}`'@temp, r.open_tag_index)
	}
	return r.find_namespace(prefix_name) or {
		return r.error_at('undeclared namespace prefix `${prefix_name}`'@temp, r.open_tag_index)
	}
}

fn (r &Reader) find_namespace(prefix_name string) ?string {
	for i := r.bindings.len - 1; i >= 0; i-- {
		if r.bindings[i].prefix == prefix_name {
			return r.bindings[i].namespace
		}
	}
	return none
}

@[params]
pub struct ParseConfig {
	keep_whitespace bool // `true` == keep whitespace only text nodes
	skip_comments   bool
	namespaces      bool = true // `true` == resolve namespace prefixes
	max_depth       int = 1000
	max_expansion   int = 16777216
	allocator       mem.Allocator // allocator for the parsed document
}

// parse returns the XML text `text` parsed into a `Document`.`
pub fn parse(text string, config ParseConfig) !Document {
	alloc := __pick_allocator(config.allocator, context.@allocator)
	r := new_reader(text,
		namespaces:    config.namespaces
		max_depth:     config.max_depth
		max_expansion: config.max_expansion
		allocator:     alloc
	)!
	open := []&Node{@allocator: alloc}
	child_starts := []int{@allocator: alloc}
	// children of all open elements
	nodes := []&Node{@allocator: alloc}
	text_sb := strings.new_builder(256, alloc)
	doc := Document{
		allocator: alloc
	}
	defer {
		r.free()
		open.free()
		child_starts.free()
		nodes.free()
		text_sb.free()
	}
	for {
		event := r.next() or {
			for n in nodes {
				doc.free_node(n)
			}
			return err
		}
		if event.kind == .text {
			text_sb.write_string(event.text)
			continue
		}
		if event.kind == .comment && config.skip_comments {
			continue
		}
		if text_sb.len > 0 {
			if config.keep_whitespace || !is_blank(text_sb.str_view()) {
				nodes << new_node(.text, '', text_sb.str_view(), alloc)
			}
			text_sb.clear()
		}
		match event.kind {
			.start_element {
				node := new_node(.element, event.name, '', alloc)
				node.namespace = clone_string(event.namespace, alloc)
				node.attributes = []Attribute{len: event.attributes.len, @allocator: alloc}
				for i, attribute in event.attributes {
					node.attributes[i] = Attribute{
						name:      clone_string(attribute.name, alloc)
						value:     clone_string(attribute.value, alloc)
						namespace: clone_string(attribute.namespace, alloc)
					}
				}
				nodes << node
				open << node
				child_starts << nodes.len
			}
			.end_element {
				node := open[open.len - 1]
				open.trim(open.len - 1)
				start := child_starts[child_starts.len - 1]
				child_starts.trim(child_starts.len - 1)
				node.children = copy_nodes(nodes, start, alloc)
				nodes.trim(start)
			}
			.end_document {
				break
			}
			else {
				nodes << new_node(node_kind(event.kind), event.name, event.text, alloc)
			}
		}
	}
	doc.nodes = copy_nodes(nodes, 0, alloc)
	nodes.trim(0)
	for n in doc.nodes {
		if n.kind == .element {
			doc.root = n
		}
	}
	doc.version = clone_string(r.version, alloc)
	doc.encoding = clone_string(r.encoding, alloc)
	doc.standalone = r.standalone
	doc.public_id = clone_string(r.public_id, alloc)
	doc.system_id = clone_string(r.system_id, alloc)
	return doc
}

fn node_kind(kind EventKind) NodeKind {
	return match kind {
		.cdata { .cdata }
		.comment { .comment }
		.processing_instruction { .processing_instruction }
		.doctype { .doctype }
		else { panic('(${@code.file}:${@code.line}) unexpected event `${kind}`') }
	}
}

// copy_nodes returns the nodes from `start` of `nodes` in an array allocated by `a`.
fn copy_nodes(nodes []&Node, start int, a mem.Allocator) []&Node {
	copy := []&Node{cap: nodes.len - start, @allocator: a}
	for i in start..nodes.len {
		copy << nodes[i]
	}
	return copy
}

fn is_blank(text string) bool {
	for i in 0..int(text.len) {
		if !is_space(text.str[i]) {
			return false
		}
	}
	return true
}

// parse_file returns the XML file in `path` parsed into a `Document`.
// See also: `parse`
pub fn parse_file(path string, config ParseConfig) !Document {
	alloc := __pick_allocator(config.allocator, context.@allocator)
	text := os.read_file(path, alloc)!
	defer {
		alloc.free(text.str)
	}
	return parse(text, config)
}
