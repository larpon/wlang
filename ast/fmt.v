// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module ast

import w
import w.types

// `// w:fmt off` disables formatting; `// w:fmt on` re-enables it.
pub const c_wfmt_off = 'w:fmt off'
pub const c_wfmt_on = 'w:fmt on'

pub struct Comment {
pub mut:
	pos      w.Pos
	text     string // raw lexeme including `//` / `/* */`
	is_block bool   // `true` for `/* ... */`, `false` for `// ...`
}

struct WfmtSpan {
	start int
	end   int
}

pub struct Fmt {
mut:
	indent      int    = -1
	indent_str  string = ' '.repeat(2)
	comments    []Comment // collected from `AST.comments`
	comment_idx int       // cursor into `comments`
	source      []u8      // raw source buffer
	wfmt_spans  []WfmtSpan
	wfmt_until  int // byte index
}

// comment_text returns the printable text of `c` (trailing whitespace trimmed for line comments).
fn (f &Fmt) comment_text(c Comment) string {
	if c.is_block {
		return c.text
	}
	return c.text.trim_right(' \t')
}

// leading writes any "pending" comments positioned before source `index`, one per line at `indents`.
fn (mut f Fmt) leading(index int, indents string) string {
	mut s := ''
	for f.comment_idx < f.comments.len && f.comments[f.comment_idx].pos.index < index {
		c := f.comments[f.comment_idx]
		if span := f.wfmt_span_for(c.pos.index) {
			if span.start >= f.wfmt_until {
				s += f.as_is(span)
				f.wfmt_until = span.end
			}
			f.comment_idx++
			continue
		}
		s += '${indents}${f.comment_text(c)}\n'
		f.comment_idx++
	}
	return s
}

// wfmt_span_for returns the `w:fmt off` region containing source `index`, if any.
fn (f &Fmt) wfmt_span_for(index int) ?WfmtSpan {
	for span in f.wfmt_spans {
		if index >= span.start && index < span.end {
			return span
		}
	}
	return none
}

// as_is returns the raw source in the span discribed by `span`.
fn (f &Fmt) as_is(span WfmtSpan) string {
	return f.source[span.start..span.end].bytestr().trim_right('\n') + '\n'
}

fn (mut f Fmt) build_wfmt_spans() {
	mut off := -1
	for c in f.comments {
		if c.is_block {
			continue
		}
		directive := c.text.trim_string_left('//').trim_space()
		if directive == c_wfmt_off {
			if off < 0 {
				off = f.line_start(c.pos.index)
			}
		} else if directive == c_wfmt_on {
			if off >= 0 {
				f.wfmt_spans << WfmtSpan{
					start: off
					end:   f.line_end(c.pos.index)
				}
				off = -1
			}
		}
	}
	if off >= 0 { // `w:fmt off` with no matching `w:fmt on`
		f.wfmt_spans << WfmtSpan{
			start: off
			end:   f.source.len
		}
	}
}

// line_start returns the byte index of the first character on the line containing `index`.
fn (f &Fmt) line_start(index int) int {
	mut i := index
	for i > 0 && f.source[i - 1] != `\n` {
		i--
	}
	return i
}

// line_end returns the byte index of the newline ending the line containing `index` (or source end).
fn (f &Fmt) line_end(index int) int {
	mut i := index
	for i < f.source.len && f.source[i] != `\n` {
		i++
	}
	return i
}

// trailing returns any trailing comment(s) (` // ...` / ` /* ... */`) for source `line`.
fn (mut f Fmt) trailing(line int) string {
	mut s := ''
	for f.comment_idx < f.comments.len && f.comments[f.comment_idx].pos.line == line {
		s += ' ${f.comment_text(f.comments[f.comment_idx])}'
		f.comment_idx++
	}
	return s
}

// Fmt.format formats `code_ast`. `source` is the source code / buffer the AST was parsed from.
pub fn Fmt.format(code_ast &AST, source []u8) string {
	mut f := Fmt{}
	return f.format(code_ast, source)
}

pub fn (mut f Fmt) format(code_ast &AST, source []u8) string {
	f.comments = code_ast.comments
	f.comment_idx = 0
	f.source = source
	f.build_wfmt_spans()
	mut s := ''
	for id in code_ast.body {
		s += f.walk(code_ast, id)
	}
	// dangling comments after last statement (e.g. trailing comments at EOF)
	s += f.leading(f.source.len + 1, '')
	return s.trim_right('\n')
}

pub fn (mut f Fmt) indents() string {
	return f.indent_str.repeat(f.indent)
}

pub fn (mut f Fmt) walk(a &AST, id StmtId) string {
	stmt := a.stmt(id)
	mut indents := f.indents()

	lead := f.leading(stmt.pos.index, indents)

	if stmt.pos.index < f.wfmt_until {
		return lead
	}
	mut s := ''
	match stmt {
		BlockStmt {
			f.indent++
			if f.indent > 0 && stmt.is_scoped {
				s += '${indents}{\n'
			}
			for st_id in stmt.body {
				s += f.walk(a, st_id)
			}
			// dangling comment(s) inside block *before* any closing `}`
			dangling := f.leading(stmt.pos.index + stmt.pos.len, f.indents())
			s += dangling
			if stmt.body.len == 0 && dangling == '' {
				s = s.trim_right('\n')
			}
			f.indent--
			indents = f.indents()
			if f.indent >= 0 && stmt.is_scoped {
				s += '${indents}}\n'
			}
		}
		DeclStmt {
			assign := if stmt.hints.has(.const) { '::' } else { ':=' }
			expr := if foreign := stmt.foreign {
				fn_marker := if foreign.is_getter { 'fn ' } else { '' }
				'\$foreign ${foreign.lib} ${fn_marker}\'${foreign.symbol}\''
			} else {
				f.expr(a, stmt.value)
			}
			s += '${indents}${stmt.ident} ${assign} ${expr}${f.trailing(stmt.pos.line)}\n'
		}
		AssertStmt {
			expr := f.expr(a, stmt.expr)
			s += '${indents}assert ${expr}${f.trailing(stmt.pos.line)}\n'
		}
		PrintStmt {
			expr := f.expr(a, stmt.expr)
			s += '${indents}${stmt.kind}(${expr})${f.trailing(stmt.pos.line)}\n'
		}
		ForStmt {
			if stmt.style == .for_in_range {
				if stmt.cond != c_nothing && stmt.incr != c_nothing {
					body := ' ${f.walk(a, stmt.body).trim(' ')}'
					s += '${indents}for ${stmt.ident} in ${f.expr(a, stmt.cond)}..${f.expr(a,
						stmt.incr)}${body}'
				}
			} else {
				mut init := ''
				if stmt.init != c_nothing {
					init = ' ${f.walk(a, stmt.init).trim('\n ')};'
				}
				mut cond := ''
				if stmt.cond != c_nothing {
					cond = ' ${f.expr(a, stmt.cond).trim('\n ')};'
				}
				mut incr := ''
				if stmt.incr != c_nothing {
					incr = ' ${f.expr(a, stmt.incr).trim('\n ')}'
				}
				body := ' ${f.walk(a, stmt.body).trim(' ')}'
				s += '${indents}for${init}${cond}${incr}${body}'
			}
		}
		ExprStmt {
			s += '${indents}${f.expr(a, stmt.expr)}${f.trailing(stmt.pos.line)}\n'
		}
		ReturnStmt {
			mut expr := ''
			if stmt.expr != c_nothing {
				expr = ' ' + f.expr(a, stmt.expr)
			}
			s += '${indents}return${expr}${f.trailing(stmt.pos.line)}\n'
		}
		BreakStmt {
			s += '${indents}break${f.trailing(stmt.pos.line)}\n'
		}
		ContinueStmt {
			s += '${indents}continue${f.trailing(stmt.pos.line)}\n'
		}
		UnionOrStructDeclStmt {
			mut fields := ''
			f.indent++
			indents = f.indents()
			for field in stmt.fields {
				fields += f.leading(field.pos.index, indents)
				fields += '${indents}${field.ident} ${f.type(field.type)}${f.trailing(field.pos.line)}\n'
			}
			f.indent--
			indents = f.indents()
			keyword := if stmt.is_union { 'union' } else { 'struct' }
			mut attr := ''
			if !stmt.attributes.is_empty() {
				mut parts := []string{}
				for attribute in stmt.attributes {
					if attribute.ident == '' {
						continue
					}
					if attribute.value != c_nothing {
						parts << '${attribute.ident}: ${f.expr(a, attribute.value)}'
					} else {
						parts << attribute.ident
					}
				}
				attr = '${indents}@[${parts.join('; ')}]\n'
			}
			s += '${attr}${indents}${keyword} ${stmt.ident} {\n${fields}}\n'
		}
		EnumDeclStmt {
			mut fields := ''
			f.indent++
			indents = f.indents()
			for field in stmt.fields {
				fields += f.leading(field.pos.index, indents)
				if field.value != c_nothing {
					fields += '${indents}${field.ident} = ${f.expr(a, field.value)}${f.trailing(field.pos.line)}\n'
				} else {
					fields += '${indents}${field.ident}${f.trailing(field.pos.line)}\n'
				}
			}
			f.indent--
			indents = f.indents()
			as_str := if stmt.as_type != .int { ' as ${stmt.as_type}' } else { '' }
			s += '${indents}enum ${stmt.ident}${as_str} {\n${fields}}\n'
		}
		AliasDeclStmt {
			s += '${indents}alias ${stmt.ident} = ${f.type(stmt.target_type)}\n'
		}
		ErrorStmt {
			s += '${indents} // Error: ${stmt.value.text.replace('\n', ' ')}\n'
		}
		SemicolonStmt {
			// NOTE: For now we just omit printing `;`.
			// wfmt should put each statement on its own line, this may or may not change at some point
		}
		CompTimeStmt {
			s += '${indents}\$${stmt.ident} ${f.walk(a, stmt.stmt)}}\n'
		}
		ImportStmt {
			mut src := f.expr(a, stmt.source)
			s += '${indents}\$import ${src} as ${stmt.alias}\n'
		}
		ContextPushStmt {
			s += '${indents}push_context ${f.walk(a, stmt.body)}'
		}
		DeferStmt {
			mode_suffix := if stmt.mode == .function { '(fn)' } else { '' }
			s += '${indents}defer${mode_suffix} ${f.walk(a, stmt.body)}'
		}
		MarkStmt {
			// s += '${indents}// <${stmt.kind} stmt>\n'
			panic('Undecided behavior at MarkStmt')
		}
	}
	return lead + s
}

fn (mut f Fmt) match_case_value(a &AST, cond_id ExprId) string {
	cond := a.expr(cond_id)
	if cond is InfixExpr {
		return f.expr(a, cond.right)
	}
	return f.expr(a, cond_id)
}

pub fn (mut f Fmt) expr(a &AST, id ExprId) string {
	if id == c_nothing {
		return ''
	}
	e := a.expr(id)
	return match e {
		NilExpr {
			if e.is_none {
				'none'
			} else {
				'nil'
			}
		}
		BasicLitExpr {
			match e.kind {
				.integer, .float, .bool {
					'${e.value}'
				}
				.string, .cstring {
					mut delim := "'"
					if e.value.contains(delim) {
						delim = '"'
					}
					prefix := if e.kind == .cstring { 'c' } else { '' }
					'${prefix}${delim}${e.value}${delim}'
				}
				.rune {
					'`${e.value}`'
				}
			}
		}
		UnionOrStructInitExpr {
			ident := e.type_ident
			mut exprs := ''
			for kv_pairs in e.fields {
				exprs += '${f.expr(a, kv_pairs.key)}: ${f.expr(a, kv_pairs.value)}\n'
			}
			exprs = exprs.trim_right('\n')
			'${ident}{${exprs}}'
		}
		ArrayInitExpr {
			mut exprs := ''
			for expr_id in e.exprs {
				exprs += '${f.expr(a, expr_id)}, '
			}
			exprs = exprs.trim_right(', ')
			'[${exprs}]'
		}
		MapInitExpr {
			mut exprs := ''
			for kv_pairs in e.kv_exprs {
				exprs += '${f.expr(a, kv_pairs.key)}: ${f.expr(a, kv_pairs.value)}\n'
			}
			exprs = exprs.trim_right('\n')
			'#{${exprs}}'
		}
		IdentExpr {
			'${e.value}'
		}
		InfixExpr {
			'${f.expr(a, e.left)} ${e.operator.lexeme} ${f.expr(a, e.right)}'
		}
		PrefixExpr {
			'${e.operator.lexeme} ${f.expr(a, e.right)}'
		}
		AssignExpr {
			'${f.expr(a, e.left)} ${e.operator.lexeme} ${f.expr(a, e.right)}'
		}
		CallExpr {
			mut args := '('
			for arg_id in e.args {
				args += '${f.expr(a, arg_id)}, '
			}
			args = args.trim_right(', ') + ')'
			or_str := if e.or_block != c_nothing {
				' or ${f.walk(a, e.or_block).trim_left(' \t').trim_right('\n')}'
			} else if e.propagate {
				'!'
			} else {
				''
			}
			'${f.expr(a, e.callee)}${args}${or_str}'
		}
		IndexExpr {
			'${f.expr(a, e.left)}[${f.expr(a, e.index)}]'
		}
		FnExpr {
			mut receiver := ''
			if recv := e.receiver() {
				receiver = ' (${recv.ident} ${recv.type.ident()})'
			}

			ident := if e.ident != '' { ' ${e.ident}' } else { '' }

			mut captures := ''
			if e.captures.len > 0 {
				captures = ' ['
				for c in e.captures {
					captures += '${c}, '
				}
				captures = captures.trim_right(', ') + ']'
			}

			mut params := '('
			for p in e.params {
				params += '${p.ident} ${f.type(p.type)}, '
			}
			params = params.trim_right(' ,') + ')'

			type_str := if return_type := e.return_type {
				' ${f.type(return_type)}'
			} else {
				''
			}

			if foreign := e.foreign {
				sym_str := if foreign.symbol != '' { " '${foreign.symbol}'" } else { '' }
				'fn${receiver}${captures}${ident}${params}${type_str} \$foreign ${foreign.lib}${sym_str}'
			} else {
				outer_indents := f.indents()
				f.indent++
				body := f.walk(a, e.body).trim_right('\n')
				f.indent--
				'fn${receiver}${captures}${ident}${params}${type_str} {\n${body}\n${outer_indents}}'
			}
		}
		MemberExpr {
			'${f.expr(a, e.left)}.${e.ident}'
		}
		GroupExpr {
			'(${f.expr(a, e.expr)})'
		}
		ErrorExpr {
			'/* Error: ${e.value.text.replace('\n', ' ')} */'
		}
		CompTimeExpr {
			'$${e.ident} ${f.expr(a, e.expr)}'
		}
		ContextExpr {
			'context'
		}
		EnumValueExpr {
			'.${e.ident}'
		}
		CompTimeConstExpr {
			'@${e.namespace}.${e.ident}'
		}
		CastExpr {
			'${f.type(e.type)}(${f.expr(a, e.expr)})'
		}
		IfExpr {
			indents := f.indents()
			if e.is_match() {
				mut s := 'match ${f.expr(a, e.match_expr)} {\n'
				f.indent++
				inner_indents := f.indents()
				s += '${inner_indents}${f.match_case_value(a, e.cond)} ${f.walk(a, e.body)}'
				for el in e.elseif {
					s += '${inner_indents}${f.match_case_value(a, el.cond)} ${f.walk(a,
						el.body)}'
				}
				if e.else != c_nothing {
					s += '${inner_indents}else ${f.walk(a, e.else)}'
				}
				f.indent--
				s += '${indents}}'
				s
			} else {
				cond_str := if e.unwrap_ident != '' {
					'${e.unwrap_ident} := ${f.expr(a, e.cond)}'
				} else {
					f.expr(a, e.cond)
				}
				mut s := 'if ${cond_str} ${f.walk(a, e.body)}'
				for el in e.elseif {
					el_body := f.walk(a, el.body)
					s = s.trim_right('\n') + '${indents} else if ${f.expr(a, el.cond)} ${el_body}'
				}
				if e.else != c_nothing {
					s = s.trim_right('\n') + '${indents} else ${f.walk(a, e.else)}'
				}
				s
			}
		}
		MarkExpr {
			// '/* <${e.kind} expr> */'
			panic('Undecided behavior at MarkExpr')
		}
	}
}

pub fn (mut f Fmt) type(type types.Type) string {
	return match type {
		types.Primitive {
			f.w_type(type.type)
		}
		types.Void {
			''
		}
		types.Struct, types.Union, types.Enum, types.Alias {
			type.ident
		}
		types.TRef, types.Deferred {
			type.ident
		}
		types.Array, types.FixedArray, types.Map, types.FnType, types.String, types.Rune,
		types.Nil, types.Err, types.FFILib {
			type.ident()
		}
		types.OptionType {
			'?' + f.type(type.value_type)
		}
		types.ResultType {
			'!' + f.type(type.value_type)
		}
	}
}

pub fn (mut f Fmt) w_type(type w.Type) string {
	return match type {
		.void {
			''
		}
		else {
			'${type}'
		}
	}
}
