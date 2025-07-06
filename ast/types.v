module ast

import w

pub type Type = ErrorType | IdentType

pub struct ErrorType {
pub mut:
	type  w.Type
	value w.WError
}

// pub fn (t ErrorType) typ() {}

pub struct IdentType {
pub mut:
	type w.Type
}

// pub fn (t IdentType) typ() {}
