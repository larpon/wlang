module interpreter

import w
import w.ast
// import w.token

pub fn make(config Config) Interpreter {
	p := Interpreter{
		config: config
		stmt:   config.stmt
	}
	return p
}

@[params]
pub struct Config {
pub:
	file string
	stmt ast.Stmt
}

pub struct Interpreter {
pub:
	config Config
mut:
	stmt ast.Stmt
pub mut:
	errors []w.WError
}

pub fn (mut ip Interpreter) evaluate(stmt ast.Stmt) {}
