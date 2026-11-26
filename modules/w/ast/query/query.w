// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w
$import w.ast
$import w.errors
$import w.facts
$import w.lexer
$import w.parser
$import w.types

$load './node.w'
$load './type.w'

// `w.ast.query` parses W code and enables programatic quering of the AST.
// NOTE: The code is only ever parsed and not checked, compiled or run

c_arena_cap :: 256 * 1024

@[params]
pub struct Config {
	load      bool // `$load '<path>'` is loaded and replaced by top-level statements of the file
	allocator mem.Allocator
}

struct Input {
	input_id w.InputId
	path     string // empty for text
	source   []u8
	code_ast &ast.Ast = nil
}

// TopStmt is a top-level statement of a document.
struct TopStmt {
	input int // index in `Doc.inputs`
	id    ast.StmtId
}

// Doc is parsed W code. `$load`ed files are parsed into their own inputs of the document.
pub struct Doc {
	inputs    []Input // the parsed file or text first
	stmts     []TopStmt // the ones of `$load`ed files in place of the `$load`
	loading   []string // real paths of the files being loaded, to find cycles
	is_load   bool
	types_reg &types.Types = nil
	facts     &facts.Facts = nil
	arena     &mem.Arena = nil
	parent    mem.Allocator // allocator of `arena`
	allocator mem.Allocator // allocator of `arena`, for all data of the document
}

// parse_file returns the W file in `path` parsed as a document.
pub fn parse_file(path string, config Config) !&Doc {
	doc := new_doc(config)
	doc.add_input(w.Input{source: path, type: .file}, path) or {
		doc.free()
		return err
	}
	return doc
}

// parse_text returns the W code `text` parsed as a document.
pub fn parse_text(text string, config Config) !&Doc {
	doc := new_doc(config)
	doc.add_input(w.Input{source: text, type: .code}, '') or {
		doc.free()
		return err
	}
	return doc
}

// decode returns W code `text` decoded as a `T`. Its top-level declarations are the fields of `T`, see `Node.decode`.
pub fn decode.<$T>(text string, a mem.Allocator) !T {
	alloc := __pick_allocator(a, context.@allocator)
	push_context {
		context.@allocator = alloc
		doc := parse_text(text, allocator: alloc)!
		defer {
			doc.free()
		}
		return doc.root().decode(T{})
	}
	return error('unreachable')
}

fn new_doc(config Config) &Doc {
	parent := __pick_allocator(config.allocator, context.@allocator)
	arena := mem.new.<mem.Arena>(parent)
	*arena = mem.make_arena(cap: c_arena_cap, grow: true, allocator: parent, label: 'w-query-arena')
	a :: arena.allocator()
	ts := types.new_types(a)
	return &Doc{
		inputs:     []Input{@allocator: a}
		stmts:      []TopStmt{@allocator: a}
		loading:    []string{@allocator: a}
		is_load:    config.load
		types_reg:  ts
		facts:      facts.new_facts(ts, a)
		arena:      arena
		parent:     parent
		allocator:  a
		@allocator: a
	}
}

// free frees the document, its nodes and their strings.
pub fn (d &Doc) free() {
	arena := d.arena
	parent := d.parent
	arena.free()
	parent.free(arena)
}

// root returns the node of all top-level declarations, see `Node`.
pub fn (d &Doc) root() Node {
	return Node{
		doc:     d
		is_root: true
	}
}

// value returns the value at `path` in the document, or a `.null` node. See `Node.value` for the path syntax.
pub fn (d &Doc) value(path string) Node {
	return d.root().value(path)
}

// value_opt returns the value at `path` in the document, or an error if there is none.
pub fn (d &Doc) value_opt(path string) !Node {
	return d.root().value_opt(path)
}

// decode returns the document decoded into `defaults`, see `Node.decode`.
pub fn (d &Doc) decode(defaults $T) !T {
	return d.root().decode(defaults)
}

// decls returns all top-level declarations: the values of `x :: <value>`, `x := <value>` and `fn x() {}`, and the
// `struct`, `union`, `enum` and `alias` declarations.
pub fn (d &Doc) decls(a mem.Allocator) []Node {
	out := []Node{@allocator: a}
	for top in d.stmts {
		code_ast := d.inputs[top.input].code_ast
		stmt := code_ast.stmt(top.id)
		match stmt.kind {
			.decl {
				out << Node{
					doc:     d
					input:   top.input
					id:      stmt.data.decl.value
					stmt_id: top.id
					key:     stmt.data.decl.ident
				}
			}
			.struct_decl {
				out << Node{
					doc:     d
					input:   top.input
					stmt_id: top.id
					key:     code_ast.struct_decl_data(stmt).ident
				}
			}
			.enum_decl {
				out << Node{
					doc:     d
					input:   top.input
					stmt_id: top.id
					key:     code_ast.enum_decl_data(stmt).ident
				}
			}
			.alias_decl {
				out << Node{
					doc:     d
					input:   top.input
					stmt_id: top.id
					key:     stmt.data.alias_decl.ident
				}
			}
			else {}
		}
	}
	return out
}

// non_decl_positions returns the positions of all top-level statements that are not declarations.
pub fn (d &Doc) non_decl_positions(a mem.Allocator) []w.Pos {
	out := []w.Pos{@allocator: a}
	for top in d.stmts {
		stmt := d.inputs[top.input].code_ast.stmt(top.id)
		if stmt.kind !in [.decl, .struct_decl, .enum_decl, .alias_decl] {
			out << stmt.pos
		}
	}
	return out
}

// format returns the parsed file or text formatted like `wlang fmt` does.
pub fn (d &Doc) format(a mem.Allocator) string {
	input := d.inputs[0]
	return '${ast.format(input.code_ast, d.types_reg, input.source, a)}\n'@(a)
}

// add_input parses `w_input` into a new input of the document and adds its top-level statements.
fn (d &Doc) add_input(w_input w.Input, path string) ! {
	a := d.allocator
	input_id := d.facts.register_input(w_input)
	input_u8 := w_input.to(.buffer_u8, a)!
	l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, keep_ignored: true, allocator: a)
	tokens :: l.lex_all()
	if l.errors.len > 0 {
		return error(d.pretty_errors(l.errors))
	}
	code_ast := ast.new_ast(a)
	p := parser.make(tokens: tokens, code_ast: code_ast, types_reg: d.types_reg, facts: d.facts, mode: .fmt, allocator: a)
	p.parse()
	if p.errors.len > 0 {
		return error(d.pretty_errors(p.errors))
	}
	d.inputs << Input{
		input_id: input_id
		path:     path.clone(a)
		source:   input_u8.buffer_u8
		code_ast: code_ast
	}
	index := int(d.inputs.len) - 1
	for id in code_ast.body {
		stmt := code_ast.stmt(id)
		if stmt.kind == .semicolon {
			continue
		}
		if d.is_load && stmt.kind == .comptime_stmt && stmt.data.ct.ct_ident == .load {
			d.load(index, code_ast.stmt(stmt.data.ct.stmt_body).data.es.expr)!
			continue
		}
		d.stmts << TopStmt{
			input: index
			id:    id
		}
	}
}

// load parses the file of `$load` path `id` of input `input` and adds its top-level statements.
fn (d &Doc) load(input int, id ast.ExprId) ! {
	a := d.allocator
	code_ast := d.inputs[input].code_ast
	e := code_ast.expr(id)
	if e.kind != .basic_lit || e.data.lit.lit_kind != .string {
		return d.error_at(e.pos, '`\$load` expects a string literal')
	}
	path := e.data.lit.value
	if !os.is_abs_path(path) {
		dir := if d.inputs[input].path == '' { os.getwd(a) } else { os.dir(d.inputs[input].path, a) }
		path = os.join_path_single(dir, path, a)
	}
	real := os.real_path(path, a)
	if real in d.loading {
		return d.error_at(e.pos, 'cyclic `\$load` of ${path}'@temp)
	}
	d.loading << real
	d.add_input(w.Input{source: path, type: .file}, path)!
	d.loading.delete(int(d.loading.len) - 1)
}

// path_of returns the path of the input of `pos`, or an empty string for text.
pub fn (d &Doc) path_of(pos w.Pos) string {
	for input in d.inputs {
		if input.input_id == pos.input_id {
			return input.path
		}
	}
	return ''
}

// pos_str returns `pos` as `<path>:<line>`, or `<line>` for text.
fn (d &Doc) pos_str(pos w.Pos) string {
	path := d.path_of(pos)
	if path == '' {
		return pos.line.str(context.temp_allocator)
	}
	return '${path}:${pos.line}'@temp
}

// error_at returns `msg` with position `pos`.
fn (d &Doc) error_at(pos w.Pos, msg string) IError {
	return IError{
		message: '${d.pos_str(pos)}: ${msg}'@error
	}
}

fn (d &Doc) pretty_errors(errs []w.WError) string {
	a := d.allocator
	out := []string{@allocator: a}
	for werr in errs {
		out << errors.pretty(d.facts, werr, false, a)
	}
	return '${out.join('\n', a)}'@error
}
