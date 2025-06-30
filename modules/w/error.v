module w

pub struct WError {
	Error
pub:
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
	path  string
	start Pos
	end   Pos
}

// msg implements the `IError.msg()` method.
pub fn (e WError) msg() string {
	location := '${e.location.path}:${e.location.start.line}:${e.location.start.col}'
	mut output := '${location}: error: ${e.text}'
	if e.details.text != '' {
		output += '\ndetails:\n${e.details.text}'
	}
	return output
}

pub fn (e WError) error() ! {
	return error(e.msg())
}
