// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

c_declaration_start :: '<?xml version="1.0" encoding="utf-8"' // start part of XML declaration

@[params]
pub struct WriterConfig {
	pretty    bool = true // `true` == each element, comment, ... on its own line, indented with `indent`
	indent    string = '\t'
	allocator mem.Allocator
}

@[params]
pub struct DeclarationConfig {
	standalone Standalone
}

pub struct Writer {
	sb             strings.Builder
	allocator      mem.Allocator
	is_pretty      bool
	indent         string
	open_names     []string // names of elements without a close tag
	has_text       []bool
	is_tag_open    bool // latest opened tag is not yet closed with `>`
	open_tag_index int // index of last encountered open tag
	has_element    bool // `true` after first open tag
}

// make_writer returns a `Writer` ready for writing.
pub fn make_writer(config WriterConfig) Writer {
	alloc := __pick_allocator(config.allocator, context.@allocator)
	return Writer{
		sb:         strings.new_builder(256, alloc)
		allocator:  alloc
		is_pretty:  config.pretty
		indent:     clone_string(config.indent, alloc)
		open_names: []string{@allocator: alloc}
		has_text:   []bool{@allocator: alloc}
	}
}

// free frees the memory of `w`.
pub fn (w &Writer) free() {
	for name in w.open_names {
		free_string(name, w.allocator)
	}
	w.open_names.free()
	w.has_text.free()
	free_string(w.indent, w.allocator)
	w.sb.free()
}

// to_string returns cloned contents of `w` written so far. The clone is allocated via `a`.
// It is an error if an element has no close tag.
// NOTE: "pretty" mode text ends with a newline
pub fn (w &Writer) to_string(a mem.Allocator) !string {
	if w.open_names.len > 0 {
		return error('xml: element `${w.open_names[w.open_names.len - 1]}` has no close tag'@error)
	}
	alloc := __pick_allocator(a, context.@allocator)
	if w.is_pretty && w.sb.len > 0 {
		return '${w.sb.str_view()}\n'@(alloc)
	}
	return w.sb.clone(alloc)
}

// declaration writes the XML declaration `<?xml version="1.0" encoding="utf-8"?>`.
// It is an error if anything was written before.
pub fn (w &Writer) declaration(config DeclarationConfig) ! {
	if w.sb.len > 0 {
		return error('xml: XML declaration must be first')
	}
	w.sb.write_string(c_declaration_start)
	if config.standalone == .yes {
		w.sb.write_string(' standalone="yes"')
	} else if config.standalone == .no {
		w.sb.write_string(' standalone="no"')
	}
	w.sb.write_string('?>')
}

// doctype writes the document type declaration `<!DOCTYPE name rest>`.
// `rest` is external identifier and/or internal subset, for example, `html` or `note SYSTEM "note.dtd"`.
// It is an error if an element was written before.
pub fn (w &Writer) doctype(name string, rest string) ! {
	w.check_doctype(name)!
	w.write_doctype(name, rest)
}

// start_element writes the open tag of element `name`, like `manifest` or `android:name`.
pub fn (w &Writer) start_element(name string) ! {
	check_name(name, 'element')!
	w.write_open_tag(name)
}

// attribute writes attribute `name` with `value` in last opened element tag.
// Use names like `xmlns:android` for namespace declarations.
// It is an error if the open tag is finished or already has attribute `name`.
pub fn (w &Writer) attribute(name string, value string) ! {
	if !w.is_tag_open {
		return error('xml: attribute `${name}` is not in an open tag'@error)
	}
	check_name(name, 'attribute')!
	if w.has_attribute(name) {
		return error('xml: duplicate attribute `${name}`'@error)
	}
	check_characters(value, 'attribute value')!
	w.write_attribute(name, value)
}

// has_attribute returns `true` if  last opened tag already contains `name` attribute.
fn (w &Writer) has_attribute(name string) bool {
	// ` name="` is only at the start of an attribute, a `"` in a value is `&quot;`
	tag := w.sb.str_view()
	end := int(tag.len) - int(name.len) - 3
	for i := w.open_tag_index; i <= end; i++ {
		if tag.str[i] == ` ` && tag.str[i + int(name.len) + 1] == `=` && tag.str[i + int(name.len) + 2] == `"`
			&& has_bytes_at(tag.str, int(tag.len), i + 1, name) {
			return true
		}
	}
	return false
}

// end_element writes the close tag of the innermost open element.
// Elements without content is written as `<name/>`.
pub fn (w &Writer) end_element() ! {
	if w.open_names.len == 0 {
		return error('xml: no element to end')
	}
	w.write_close_tag()
}

// text writes `content` escaped as the text of the innermost open element.
pub fn (w &Writer) text(content string) ! {
	w.check_text('text', content)!
	w.write_text(content)
}

// cdata writes `content` as a CDATA section of the innermost open element.
// A `]]>` in `content` splits section in two.
pub fn (w &Writer) cdata(content string) ! {
	w.check_text('CDATA section', content)!
	w.write_cdata(content)
}

// comment writes comment `<!--content-->`.
// It is an error if `content` contains `--` or ends with `-`.
pub fn (w &Writer) comment(content string) ! {
	check_comment(content)!
	w.write_comment(content)
}

// processing_instruction writes the processing instruction `<?target data?>`.
// It is an error if `data` contains `?>`.
pub fn (w &Writer) processing_instruction(target string, data string) ! {
	check_processing_instruction(target, data)!
	w.write_processing_instruction(target, data)
}

// write_node writes node `n` and all nodes in it.
// All nodes are checked first, nothing is written if one is invalid.
pub fn (w &Writer) write_node(n &Node) ! {
	w.check_node(n, w.open_names.len > 0)!
	w.write_checked_node(n)
}

fn (w &Writer) check_node(n &Node, is_in_element bool) ! {
	match n.kind {
		.element {
			check_name(n.name, 'element')!
			for i, attribute in n.attributes {
				check_name(attribute.name, 'attribute')!
				check_characters(attribute.value, 'attribute value')!
				for j in 0..i {
					if n.attributes[j].name == attribute.name {
						return error('xml: duplicate attribute `${attribute.name}`'@error)
					}
				}
			}
			for child in n.children {
				w.check_node(child, true)!
			}
		}
		.text, .cdata {
			if !is_in_element {
				return error('xml: ${n.kind} node is not in an element'@error)
			}
			check_characters(n.text, 'text')!
		}
		.comment {
			check_comment(n.text)!
		}
		.processing_instruction {
			check_processing_instruction(n.name, n.text)!
		}
		.doctype {
			if is_in_element {
				return error('xml: doctype must be before the root element')
			}
			w.check_doctype(n.name)!
		}
	}
}

fn (w &Writer) write_checked_node(n &Node) {
	match n.kind {
		.element {
			w.write_open_tag(n.name)
			for attribute in n.attributes {
				w.write_attribute(attribute.name, attribute.value)
			}
			for child in n.children {
				if child.kind == .text || child.kind == .cdata {
					// indenting content of an element with text would add, well... text
					w.has_text[w.has_text.len - 1] = true
					break
				}
			}
			for child in n.children {
				w.write_checked_node(child)
			}
			w.write_close_tag()
		}
		.text {
			w.write_text(n.text)
		}
		.cdata {
			w.write_cdata(n.text)
		}
		.comment {
			w.write_comment(n.text)
		}
		.processing_instruction {
			w.write_processing_instruction(n.name, n.text)
		}
		.doctype {
			w.write_doctype(n.name, n.text)
		}
	}
}

fn (w &Writer) check_doctype(name string) ! {
	if w.has_element || w.open_names.len > 0 {
		return error('xml: doctype must be before the root element')
	}
	check_name(name, 'doctype')!
}

fn (w &Writer) check_text(what string, content string) ! {
	if w.open_names.len == 0 {
		return error('xml: ${what} is not in an element'@error)
	}
	check_characters(content, what)!
}

fn check_name(name string, what string) ! {
	if !is_valid_name(name) {
		return error('xml: invalid ${what} name `${name}`'@error)
	}
}

fn check_comment(content string) ! {
	check_characters(content, 'comment')!
	if content.contains('--') || content.ends_with('-') {
		return error('xml: comment `${content}` contains `--` or ends with `-`'@error)
	}
}

fn check_processing_instruction(target string, data string) ! {
	if !is_valid_name(target) || equals_ignore_case(target, 'xml') {
		return error('xml: invalid processing instruction target `${target}`'@error)
	}
	check_characters(data, 'processing instruction')!
	if data.contains('?>') {
		return error('xml: processing instruction data `${data}` contains `?>`'@error)
	}
}

// check_characters checks that `s` contains no control character not allowed in XML.
fn check_characters(s string, what string) ! {
	for i in 0..int(s.len) {
		c := s.str[i]
		if c < ` ` && c != `\n` && c != `\r` && c != `\t` {
			return error('xml: invalid character ${int(c)} in ${what}'@error)
		}
	}
}

fn (w &Writer) write_doctype(name string, rest string) {
	w.start_node()
	w.sb.write_string('<!DOCTYPE ')
	w.sb.write_string(name)
	if rest.len > 0 {
		w.sb.write_byte(` `)
		w.sb.write_string(rest)
	}
	w.sb.write_byte(`>`)
}

fn (w &Writer) write_open_tag(name string) {
	w.start_node()
	w.open_tag_index = w.sb.len
	w.sb.write_byte(`<`)
	w.sb.write_string(name)
	w.open_names << clone_string(name, w.allocator)
	w.has_text << false
	w.is_tag_open = true
	w.has_element = true
}

fn (w &Writer) write_attribute(name string, value string) {
	w.sb.write_byte(` `)
	w.sb.write_string(name)
	w.sb.write_string('="')
	w.write_escaped(value, true)
	w.sb.write_byte(`"`)
}

fn (w &Writer) write_close_tag() {
	last := w.open_names.len - 1
	name := w.open_names[last]
	if w.is_tag_open {
		w.sb.write_string('/>')
		w.is_tag_open = false
	} else {
		if w.is_pretty && !w.has_text[last] {
			w.write_newline(last)
		}
		w.sb.write_string('</')
		w.sb.write_string(name)
		w.sb.write_byte(`>`)
	}
	free_string(name, w.allocator)
	w.open_names.trim(last)
	w.has_text.trim(last)
}

fn (w &Writer) write_text(content string) {
	w.start_text()
	w.write_escaped(content, false)
}

fn (w &Writer) write_cdata(content string) {
	w.start_text()
	w.sb.write_string('<![CDATA[')
	start := 0
	for i := 0; i + 2 < int(content.len); i++ {
		if has_bytes_at(content.str, int(content.len), i, ']]>') {
			w.sb.write_ptr(content.str + start, i + 2 - start)
			w.sb.write_string(']]><![CDATA[')
			start = i + 2
		}
	}
	w.sb.write_ptr(content.str + start, int(content.len) - start)
	w.sb.write_string(']]>')
}

fn (w &Writer) start_text() {
	w.finish_open_tag()
	w.has_text[w.has_text.len - 1] = true
}

fn (w &Writer) write_comment(content string) {
	w.start_node()
	w.sb.write_string('<!--')
	w.sb.write_string(content)
	w.sb.write_string('-->')
}

fn (w &Writer) write_processing_instruction(target string, data string) {
	w.start_node()
	w.sb.write_string('<?')
	w.sb.write_string(target)
	if data.len > 0 {
		w.sb.write_byte(` `)
		w.sb.write_string(data)
	}
	w.sb.write_string('?>')
}

// start_node closed last opened tag and starts a line of a new node.
fn (w &Writer) start_node() {
	w.finish_open_tag()
	if !w.is_pretty || w.sb.len == 0 {
		return
	}
	level := w.open_names.len
	if level > 0 && w.has_text[level - 1] {
		return
	}
	w.write_newline(level)
}

fn (w &Writer) finish_open_tag() {
	if w.is_tag_open {
		w.sb.write_byte(`>`)
		w.is_tag_open = false
	}
}

fn (w &Writer) write_newline(level int) {
	w.sb.write_byte(`\n`)
	for _ in 0..level {
		w.sb.write_string(w.indent)
	}
}

// write_escaped writes `s` with `&`, `<` and `>` as entity references,
fn (w &Writer) write_escaped(s string, is_attribute bool) {
	start := 0
	for i in 0..int(s.len) {
		c := s.str[i]
		if c >= `?` || (c >= ` ` && c != `&` && c != `<` && c != `>` && c != `"`)
			|| (!is_attribute && (c == `"` || c == `\n` || c == `\t`)) {
			continue
		}
		w.sb.write_ptr(s.str + start, i - start)
		start = i + 1
		match c {
			`&` { w.sb.write_string('&amp;') }
			`<` { w.sb.write_string('&lt;') }
			`>` { w.sb.write_string('&gt;') }
			`"` { w.sb.write_string('&quot;') }
			`\n` { w.sb.write_string('&#10;') }
			`\r` { w.sb.write_string('&#13;') }
			`\t` { w.sb.write_string('&#9;') }
			else { panic('(${@code.file}:${@code.line}) unexpected character ${int(c)}, `check_characters` allows it') }
		}
	}
	w.sb.write_ptr(s.str + start, int(s.len) - start)
}
