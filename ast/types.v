module ast

import w

pub type Type = ErrorType | PrimitiveType

pub fn Type.primitive(w_type w.Type) PrimitiveType {
  return PrimitiveType {
    type: w_type
  }
}

pub struct ErrorType {
pub mut:
	type  w.Type
	value w.WError
}

// pub fn (t ErrorType) typ() {}

pub struct PrimitiveType {
pub mut:
	type w.Type
}

// pub fn (t PrimitiveType) typ() {}
