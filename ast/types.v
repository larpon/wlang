module ast

import w

pub type Type = ErrorType | PrimitiveType | FnType | UserType

pub struct Types {
mut:
	idents map[string]Type
}

pub fn (mut t Types) register_ident(ident string, type Type) {
	t.idents[ident] = type
}

pub fn (t &Types) get_ident(ident string) ?Type {
	return t.idents[ident] or { none }
}

pub fn Type.primitive(w_type w.Type) PrimitiveType {
	return PrimitiveType{
		type: w_type
	}
}

pub fn Type.user(ident string, w_type w.Type) UserType {
	return UserType{
		ident: ident
		type:  w_type
	}
}

pub fn (t Type) w() w.Type {
	return t.type
}

pub struct ErrorType {
pub mut:
	type  w.Type
	value w.WError
}

pub struct UserType {
pub mut:
	ident string
	type  w.Type
}

pub struct PrimitiveType {
pub mut:
	type w.Type
}

pub struct FnType {
pub:
	type w.Type = .function
pub mut:
	params []Type
	ret    Type
}
