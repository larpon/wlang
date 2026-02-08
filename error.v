module w

pub enum WErrorArea as u8 {
	lexer
	parser
	types
	ast
	vm
	bytecode_compiler
	cat
}

pub struct WError {
pub:
	area    WErrorArea
	origin  string
	text    string
	pos     Pos
	details Details
}

@[params]
pub struct Details {
pub:
	text string
}
