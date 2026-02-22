module types

import w
// import w.ast

pub const c_type_nil = Type(Nil(`\0`))
pub const c_type_void = Type(Void(0))
pub const c_type_unknown = Type(Primitive{
	type: .unknown
})

pub type Type = Err
	| TRef
	| Nil
	| Void
	| Primitive
	| Pointer
	| Array
	| FnType
	| Map
	| String
	| Struct
	| FFILib

pub fn (t Type) ident() string {
	match t {
		Primitive, Nil, Void, Pointer, Array, FnType, Map, String, Struct, Err, TRef, FFILib {
			return t.ident()
		}
	}
}

pub fn (t Type) debug() string {
	match t {
		Primitive, Nil, Pointer, Array, FnType, Map, String, Err, FFILib {
			return t.ident()
		}
		Void, Struct, TRef {
			return t.debug()
		}
	}
}

pub fn (t Type) is_unknown() bool {
	if t is Primitive {
		return t.type == .unknown
	}
	return false
}

// TODO: get rid of this
pub fn (t Type) w() w.Type {
	return match t {
		Primitive {
			t.type
		}
		Void {
			w.Type.void
		}
		Array {
			w.Type.array_dynamic
		}
		FnType {
			w.Type.function
		}
		Map {
			w.Type.map
		}
		String {
			w.Type.string
		}
		Struct {
			w.Type.struct
		}
		FFILib {
			w.Type.ffi_lib // TODO: use w.Type.void ???
		}
		TRef {
			panic('(${@FILE_LINE}) can not get W type of TRef (type reference): "${t.scope_id}.${t.ident}"')
			// w.Type.voidptr
		}
		Err {
			panic('(${@FILE_LINE}) can not get W type of error: "${t.value.text}"')
		}
		Nil {
			panic('(${@FILE_LINE}) can not get W type of Nil: "${t.ident()}"')
		}
		Pointer {
			panic('(${@FILE_LINE}) can not get W type of Pointer: "${t.ident()}"')
		}
	}
}

pub type Object = Fn | Var | Type

pub fn (obj &Object) type() Type {
	return match obj {
		Fn {
			obj.signature
		}
		Var {
			obj.type
		}
		Type {
			obj
		}
	}
}

pub struct Pointer {
pub:
	type Type
}

pub struct TRef {
pub mut:
	scope_id string
	ident    string
}

pub struct Err {
pub mut:
	value w.WError
}

pub fn primitive(t w.Type) Primitive {
	assert t in w.c_primitives
	return Primitive{
		type: t
		// TODO: size: ?
	}
}

pub struct Primitive {
pub:
	type w.Type
	size u8
}

pub struct Array {
pub:
	value_type Type
}

pub struct Parameter {
pub:
	ident string
	type  Type
}

pub struct FnType {
pub:
	params []Parameter
	// captures    []string
	return_type  ?Type
	foreign_type ?Type
}

pub struct Map {
pub:
	key_type   Type
	value_type Type
}

pub struct Field {
pub:
	ident string
	type  Type
}

pub struct Method {
pub:
	ident string
	type  FnType
}

pub struct Struct {
pub:
	ident string
pub mut:
	fields  []Field
	methods []Method
}

pub fn (mut s Struct) remove_method(ident string) {
	for i in 0 .. s.methods.len {
		method := s.methods[i]
		if method.ident == ident {
			$if trace_facts ? {
				eprintln('> facts(types) removing method "${ident}" from Type() ${s.ident}')
			}
			s.methods.delete(i)
			return
		}
	}
}

pub fn (s Struct) get_type_of_member(ident string, member_type w.MemberType) Type {
	for field in s.fields {
		if field.ident == ident {
			return field.type
		}
	}
	for method in s.methods {
		if method.ident == ident {
			return method.type
		}
	}
	return Err{
		value: w.WError{
			area: .types
			text: '(${@FILE_LINE}) struct member ${s.ident}.${ident} could not be found'
		}
	}
}

pub fn (s Struct) member_type(ident string) w.MemberType {
	for field in s.fields {
		if field.ident == ident {
			return .field
		}
	}
	for method in s.methods {
		if method.ident == ident {
			return .method
		}
	}
	panic('(${@FILE_LINE}) struct member ${s.ident}.${ident} could not be found')
}

pub fn (s Struct) has_member(ident string, member_type w.MemberType) bool {
	match member_type {
		.field {
			for field in s.fields {
				if field.ident == ident {
					return true
				}
			}
		}
		.method {
			for method in s.methods {
				if method.ident == ident {
					return true
				}
			}
		}
	}
	return false
}

// FFILib represents an external C library declared via `$system_library 'name'`.
pub struct FFILib {
pub:
	lib  string // the system library name, e.g. 'libm'
	type w.FFILibType
}

pub fn (f FFILib) ident() string {
	// TODO: proper ident representation for FFI libraries
	return 'ffi_lib(${f.lib})'
}

pub type String = u8
pub type Void = u8
pub type Nil = u8

pub fn (tr TRef) ident() string {
	return tr.ident
}

pub fn (tr TRef) debug() string {
	return '${tr.scope_id}.${tr.ident}'
}

pub fn (e Err) ident() string {
	return e.value.text
}

pub fn (p Primitive) ident() string {
	if p.type in w.c_primitives {
		return '${p.type}'
	}
	panic('(${@FILE_LINE}) invalid or unimplemented for "${p.type}"')
}

pub fn (a Array) ident() string {
	return '[]${a.value_type.ident()}'
}

pub fn (ft FnType) ident() string {
	mut ident := 'fn ('
	for i, param in ft.params {
		if param.ident != '' {
			ident += '${param.ident} '
		}
		ident += param.type.ident()
		if i < ft.params.len - 1 {
			ident += ', '
		}
	}
	mut return_type_ident := ''
	if rt := ft.return_type {
		return_type_ident = rt.ident()
	}
	ident += ') ${return_type_ident}'.trim_space()
	return ident
}

pub fn (m Map) ident() string {
	return '#[${m.key_type.ident()}]${m.value_type.ident()}'
}

pub fn (s String) ident() string {
	return 'string'
}

pub fn (n Nil) ident() string {
	return 'NIL'
}

pub fn (p Pointer) ident() string {
	return '&${p.type.ident()}'
}

pub fn (v Void) ident() string {
	return ''
}

pub fn (v Void) debug() string {
	return 'void'
}

pub fn (s Struct) ident() string {
	return s.ident
}

pub fn (s Struct) debug() string {
	mut ident := '${s.ident}{'
	for field in s.fields {
		ident += ' ${field.ident}, '
	}
	ident = ident.trim_right(' ,')
	if s.methods.len > 0 {
		ident += ' + ${s.methods.len} methods'
	}
	ident += ' }'
	return ident
}

// Objects

pub struct Fn {
pub:
	ident     string
	signature Type
}

pub struct Var {
pub:
	// pos   token.Pos
	ident string
pub mut:
	type Type
}
