// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

$load './names.w'
$load './writer.w'
$load './input.w'
$load './reader.w'
$load './dtd.w'

pub enum NodeKind {
	element
	text
	cdata
	comment
	processing_instruction
	doctype
}

pub enum Standalone {
	unspecified // no `standalone` in the XML declaration
	yes
	no
}

pub struct Attribute {
	name      string // name *including* prefix, like `android:name`
	value     string
	namespace string // namespace URI of prefix, `''` for none or unresolved
}

pub struct Node {
	kind       NodeKind
	name       string // name of element *including* prefix
	text       string // content of text, CDATA or comment node
	namespace  string // namespace URI of element, `''` for none or unresolved
	attributes []Attribute
	children   []&Node
}

pub struct Document {
	nodes      []&Node
	root       &Node
	version    string // XML version XML declaration or `''`
	encoding   string // XML encoding declaration or `''`
	standalone Standalone
	public_id  string
	system_id  string
	allocator  mem.Allocator
}

@[params]
pub struct DocumentConfig {
	allocator mem.Allocator
}

// make_document returns a `Document` with root element `root_name`.
pub fn make_document(root_name string, config DocumentConfig) Document {
	alloc := __pick_allocator(config.allocator, context.@allocator)
	doc := Document{
		nodes:     []&Node{@allocator: alloc}
		allocator: alloc
	}
	doc.root = doc.new_element(root_name)
	doc.nodes << doc.root
	return doc
}

// free frees memory of document `d` including all child nodes.
pub fn (doc &Document) free() {
	for n in doc.nodes {
		doc.free_node(n)
	}
	doc.nodes.free()
	free_string(doc.version, doc.allocator)
	free_string(doc.encoding, doc.allocator)
	free_string(doc.public_id, doc.allocator)
	free_string(doc.system_id, doc.allocator)
}

// free_node frees the memory of `n` including all child nodes.
// free_node is useful for document nodes that are not referenced by any other nodes in the document.
pub fn (doc &Document) free_node(n &Node) {
	for child in n.children {
		doc.free_node(child)
	}
	n.children.free()
	for attribute in n.attributes {
		free_attribute(attribute, doc.allocator)
	}
	n.attributes.free()
	free_string(n.name, doc.allocator)
	free_string(n.text, doc.allocator)
	free_string(n.namespace, doc.allocator)
	doc.allocator.free(n)
}

fn free_attribute(attribute Attribute, a mem.Allocator) {
	free_string(attribute.name, a)
	free_string(attribute.value, a)
	free_string(attribute.namespace, a)
}

// to_xml returns the document as an XML string, or an error if a node is invalid.
pub fn (doc &Document) to_xml(config WriterConfig) !string {
	w := make_writer(config)
	defer {
		w.free()
	}
	w.declaration(standalone: doc.standalone)!
	for n in doc.nodes {
		w.write_node(n)!
	}
	return w.to_string(config.allocator)
}

// new_node returns node allocated by `a` with copies of `name` and `text`.
fn new_node(kind NodeKind, name string, text string, a mem.Allocator) &Node {
	return &Node{
		kind:       kind
		name:       clone_string(name, a)
		text:       clone_string(text, a)
		attributes: []Attribute{@allocator: a}
		children:   []&Node{@allocator: a}
		@allocator: a
	}
}

// new_element returns a new element `name` of `doc`.
pub fn (doc &Document) new_element(name string) &Node {
	if !is_valid_name(name) {
		panic('xml: invalid element name `${name}`')
	}
	return new_node(.element, name, '', doc.allocator)
}

// new_text returns a new text node of the document.
pub fn (doc &Document) new_text(text string) &Node {
	return new_node(.text, '', text, doc.allocator)
}

// new_cdata returns a new CDATA section of the document.
pub fn (doc &Document) new_cdata(text string) &Node {
	return new_node(.cdata, '', text, doc.allocator)
}

// new_comment returns a new comment of the document.
pub fn (doc &Document) new_comment(text string) &Node {
	return new_node(.comment, '', text, doc.allocator)
}

// new_processing_instruction returns a new processing instruction `<?target data?>`.
pub fn (doc &Document) new_processing_instruction(target string, data string) &Node {
	return new_node(.processing_instruction, target, data, doc.allocator)
}

// set_attribute sets attribute `name` of element `n` to `value`.
pub fn (doc &Document) set_attribute(n &Node, name string, value string) {
	if n.kind != .element {
		panic('xml: attribute `${name}` is not on an element')
	}
	if !is_valid_name(name) {
		panic('xml: invalid attribute name `${name}`')
	}
	for i in 0..n.attributes.len {
		if n.attributes[i].name == name {
			free_string(n.attributes[i].value, doc.allocator)
			n.attributes[i].value = clone_string(value, doc.allocator)
			return
		}
	}
	n.attributes << Attribute{
		name:  clone_string(name, doc.allocator)
		value: clone_string(value, doc.allocator)
	}
}

// remove_attribute removes attribute `name` of `n`.
// remove_attribute returns `true` if `n` was removed.
pub fn (doc &Document) remove_attribute(n &Node, name string) bool {
	for i in 0..n.attributes.len {
		if n.attributes[i].name == name {
			free_attribute(n.attributes[i], doc.allocator)
			n.attributes.delete(i)
			return true
		}
	}
	return false
}

// remove_child removes child `index` of `n` and free it.
pub fn (doc &Document) remove_child(n &Node, index int) {
	doc.free_node(n.detach_child(index))
}

// append_child adds `child` after last child of element `n`.
// `child` must be a node of same document and not occur in any other node.
pub fn (n &Node) append_child(child &Node) {
	n.check_parent(child)
	n.children << child
}

// insert_child inserts `child` as child `index` of element `n`.
pub fn (n &Node) insert_child(index int, child &Node) {
	n.check_parent(child)
	n.children.insert(index, child)
}

// detach_child removes child `index` of `n` and returns it.
// NOTE: returned node is a node of the document. It can be safely freed by `Document.free_node`
pub fn (n &Node) detach_child(index int) &Node {
	child := n.children[index]
	n.children.delete(index)
	return child
}

fn (n &Node) check_parent(child &Node) {
	if n.kind != .element {
		panic('xml: `.${n.kind}` node has no children')
	}
	if child.kind == .doctype {
		panic('xml: doctype is not a child of an element')
	}
}

// attribute_value returns the value of attribute `name`, like `android:name`, or `none`.
pub fn (n &Node) attribute_value(name string) ?string {
	for attribute in n.attributes {
		if attribute.name == name {
			return attribute.value
		}
	}
	return none
}

// attribute_value_ns returns the value of attribute `name` in namespace `namespace`, or `none`.
pub fn (n &Node) attribute_value_ns(namespace string, name string) ?string {
	for attribute in n.attributes {
		if attribute.namespace == namespace && local_name(attribute.name) == name {
			return attribute.value
		}
	}
	return none
}

// is_element returns `true` if `n` is element `name`.
pub fn (n &Node) is_element(name string) bool {
	return n.kind == .element && n.name == name
}

// is_element_ns returns `true` if `n` is element `name` in namespace `namespace`.
pub fn (n &Node) is_element_ns(namespace string, name string) bool {
	return n.kind == .element && n.namespace == namespace && local_name(n.name) == name
}

// find_child returns first child element `name` of `n`, or `none`.
pub fn (n &Node) find_child(name string) ?&Node {
	for child in n.children {
		if child.is_element(name) {
			return child
		}
	}
	return none
}

// find_child_ns returns first child element `name` in namespace `namespace` of `n`, or `none`.
pub fn (n &Node) find_child_ns(namespace string, name string) ?&Node {
	for child in n.children {
		if child.is_element_ns(namespace, name) {
			return child
		}
	}
	return none
}

// find_children returns all child elements `name` of `n`.
pub fn (n &Node) find_children(name string, a mem.Allocator) []&Node {
	found := []&Node{@allocator: __pick_allocator(a, context.@allocator)}
	for child in n.children {
		if child.is_element(name) {
			found << child
		}
	}
	return found
}

// child_elements returns all child elements of `n`.
pub fn (n &Node) child_elements(a mem.Allocator) []&Node {
	found := []&Node{@allocator: __pick_allocator(a, context.@allocator)}
	for child in n.children {
		if child.kind == .element {
			found << child
		}
	}
	return found
}

// find_descendant returns first element `name` in `n`, or `none`.
pub fn (n &Node) find_descendant(name string) ?&Node {
	for child in n.children {
		if child.is_element(name) {
			return child
		}
		if found := child.find_descendant(name) {
			return found
		}
	}
	return none
}

// find_descendants returns all elements `name` in `n`.
pub fn (n &Node) find_descendants(name string, a mem.Allocator) []&Node {
	found := []&Node{@allocator: __pick_allocator(a, context.@allocator)}
	n.add_descendants(name, &found)
	return found
}

fn (n &Node) add_descendants(name string, found &[]&Node) {
	for child in n.children {
		if child.is_element(name) {
			found << child
		}
		child.add_descendants(name, found)
	}
}

// text_content returns text and CDATA sections of `n` and of all nodes in it.
pub fn (n &Node) text_content(a mem.Allocator) string {
	alloc := __pick_allocator(a, context.@allocator)
	sb := strings.new_builder(64, alloc)
	n.write_text_content(sb)
	text := sb.clone(alloc)
	sb.free()
	return text
}

fn (n &Node) write_text_content(sb strings.Builder) {
	if n.kind == .text || n.kind == .cdata {
		sb.write_string(n.text)
		return
	}
	for child in n.children {
		child.write_text_content(sb)
	}
}

// to_xml returns `n` as an XML string, or an error if a node is invalid.
pub fn (n &Node) to_xml(config WriterConfig) !string {
	w := make_writer(config)
	defer {
		w.free()
	}
	w.write_node(n)!
	return w.to_string(config.allocator)
}

// clone_string returns a copy of `s` allocated by `a`, or `''` if `s` is empty.
fn clone_string(s string, a mem.Allocator) string {
	if s.len == 0 {
		return ''
	}
	return s.clone(a)
}

// free_string frees `s` if it is not empty.
fn free_string(s string, a mem.Allocator) {
	if s.len > 0 {
		a.free(s.str)
	}
}
