module compiler

import w
import w.util
import w.token
import w.vm.chunk { Chunk, Meta }
import w.vm.value as _

const c_local_stack_max = $d('local_stack', 256)

@[params]
pub struct Config {
pub:
	file   string
	source string
	dump   bool
}

pub struct Local {
pub mut:
	tok   token.Token
	depth int
	meta  Meta
}

pub struct Compiler {
pub:
	config Config
mut:
	locals      [$d('local_stack', 256)]Local
	locals_len  int
	scope_depth int
	source      []u8
	parser      &Parser = unsafe { nil }
pub mut:
	errors []w.WError
	// TODO: figure access pattern of this global
	current &Compiler = unsafe { nil }
}

pub fn (mut c Compiler) parse() !Chunk {
	c.parser = new_parser(c.config)
	// TODO: clean up this reference mess C is horrible in this regard...
	mut p := c.parser
	p.current = c.current
	c.source = p.source
	chnk := p.parse()!

	if p.errors.len > 0 {
		c.errors << p.errors
	}
	unsafe { free(c.parser) }
	return chnk
}

pub fn (mut c Compiler) begin_scope() {
	c.scope_depth++
}

pub fn (mut c Compiler) end_scope() {
	c.scope_depth--

	for c.locals_len > 0 && c.locals[c.locals_len - 1].depth > c.scope_depth {
		c.parser.emit_op(.pop)
		c.locals_len--
	}
}

pub fn (mut c Compiler) resolve_local(tok token.Token) int {
	// resolveLocal
	for i := c.locals_len - 1; i >= 0; i-- {
		local := c.locals[i]
		if tok.lexeme == local.tok.lexeme {
			if local.depth == -1 {
				c.error('can not read local variable "${tok.lexeme}" in its own initializer',
					pos: tok.pos()
				)
				// return -1
			}
			return i
		}
	}
	return -1
}

pub fn (c &Compiler) get_local_index(tok token.Token) int {
	for i := c.locals_len - 1; i >= 0; i-- {
		local := c.locals[i]
		if tok.lexeme == local.tok.lexeme {
			return i
		}
	}
	return -1
}

pub fn (mut c Compiler) add_local(tok token.Token, meta Meta) {
	if c.locals_len >= c_local_stack_max {
		c.error('too many local variables in function', pos: tok.pos())
		return
	}
	// Local* local = &current->locals[current->localCount++];
	// local->name = name;
	// local->depth = current->scopeDepth;
	c.locals[c.locals_len].tok = tok
	c.locals[c.locals_len].depth = -1 // c.scope_depth
	c.locals[c.locals_len].meta = meta
	c.locals_len++
}

pub fn (mut c Compiler) mark_initialized() {
	c.locals[c.locals_len - 1].depth = c.scope_depth
}

pub fn (mut c Compiler) mark_const() {
	c.locals[c.locals_len - 1].meta.is_const = true
}

pub fn new_parser(config Config) &Parser {
	p := &Parser{
		config: config
	}
	return p
}

pub fn new(config Config) &Compiler {
	c := &Compiler{
		config: config
	}
	return c
}

pub fn (mut c Compiler) error(msg string, error_config ErrorConfig) {
	details := error_config.details
	mut text := msg
	if c.source.len > 0 {
		// TODO: yuk-sauce but good enough for now
		source := c.source
		pos := error_config.pos
		// NOTE: pos.index == start of token
		mut index_of_eol_above := util.index(source, `\n`, pos.index, -1) + 1
		if index_of_eol_above < 0 {
			index_of_eol_above = 0
		}
		mut index_of_start_above := util.index(source, `\n`, index_of_eol_above, -1) - 1
		excerpt_before := source#[index_of_start_above..index_of_eol_above].clone()

		mut index_of_eol := util.index(source, `\n`, pos.index, 1)
		if index_of_eol < 0 {
			index_of_eol = source.len
		}
		excerpt_mid := source#[index_of_eol_above..index_of_eol].clone()

		mut index_of_eol_below := util.index(source, `\n`, index_of_eol, 1)
		excerpt_after := source#[index_of_eol..index_of_eol_below].clone()
		mut excerpt := ''

		if excerpt_before.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_before.data) }
		}
		if excerpt_mid.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_mid.data) }
			excerpt_underline := ' '.repeat(pos.index - index_of_eol_above) + '~'.repeat(pos.len)
			excerpt += '\n' + excerpt_underline
		}
		if excerpt_after.len > 0 {
			excerpt += unsafe { tos_clone(excerpt_after.data) }
		}
		text += '\n' + excerpt
	}

	c.errors << w.WError{
		text:     text
		location: w.Location{
			path: if c.config.file != '' { c.config.file } else { 'memory.w' }
			pos:  error_config.pos
		}
		details:  details
	}

	// TODO: make logic for syncronization of parser state somehow:
	// https://craftinginterpreters.com/parsing-expressions.html#synchronizing-a-recursive-descent-parser
	// p.next() // advance just one token after error for now...
}
