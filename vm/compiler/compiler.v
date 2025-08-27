module compiler

import w
import w.token
import w.vm.chunk { Chunk }
import w.vm.value as _

const c_locals = $d('local_stack', 256)

pub struct Local {
	name  token.Token
	depth int
}

pub struct Compiler {
	config Config
mut:
	locals      [$d('local_stack', 256)]Local
	locals_len  int
	scope_depth int
pub mut:
	errors []w.WError
}

pub fn (mut c Compiler) parse() !Chunk {
	mut p := make_parser(c.config)
	chnk := p.parse()!

	if p.errors.len > 0 {
		c.errors << p.errors
	}
	return chnk
}

pub fn make_parser(config Config) Parser {
	p := Parser{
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
