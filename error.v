module w

pub enum WErrorArea as u8 {
	lexer
	parser
	cat
	interpret
}

pub struct WError {
	Error
pub:
	area     WErrorArea
	origin   string
	text     string
	location Location
	details  Details
}

@[params]
pub struct Details {
pub:
	text string
}

@[params]
pub struct Location {
pub:
	path string
	pos  Pos
}

// msg implements the `IError.msg()` method.
pub fn (e WError) msg() string {
	location := '${e.location.path}:${e.location.pos.line}:${e.location.pos.col}'
	mut output := '${location}: error: ${e.text}'
	if e.details.text != '' {
		output += '\ndetails:\n${e.details.text}'
	}
	return output
}

pub fn (e WError) error() ! {
	return error(e.msg())
}
