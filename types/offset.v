// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module types

// offset returns `t` with any `ast.ExprId`s offset by `off`.
pub fn (t Type) offset(off u32) Type {
	return match t {
		FixedArray {
			Type(FixedArray{
				value_type: t.value_type.offset(off)
				len:        t.len
				len_expr:   offset_id(t.len_expr, off)
				refs:       t.refs
			})
		}
		PolyValue {
			Type(PolyValue{
				value: t.value
				expr:  offset_id(t.expr, off)
				refs:  t.refs
			})
		}
		Array {
			Type(Array{
				value_type: t.value_type.offset(off)
				refs:       t.refs
			})
		}
		Map {
			Type(Map{
				key_type:   t.key_type.offset(off)
				value_type: t.value_type.offset(off)
				refs:       t.refs
			})
		}
		OptionType {
			Type(OptionType{
				value_type: t.value_type.offset(off)
				refs:       t.refs
			})
		}
		ResultType {
			Type(ResultType{
				value_type: t.value_type.offset(off)
				refs:       t.refs
			})
		}
		Alias {
			Type(Alias{
				ident:       t.ident
				target_type: t.target_type.offset(off)
				refs:        t.refs
			})
		}
		FnType {
			mut params := []Parameter{cap: t.params.len}
			for param in t.params {
				params << Parameter{
					ident:       param.ident
					type:        param.type.offset(off)
					is_variadic: param.is_variadic
				}
			}
			Type(FnType{
				params:      params
				return_type: opt_type(offset_opt(t.return_type.get(), off))
				foreign:     t.foreign
				refs:        t.refs
			})
		}
		Struct {
			Type(Struct{
				...t
				fields: t.fields.offset(off)
			})
		}
		Union {
			Type(Union{
				...t
				fields: t.fields.offset(off)
			})
		}
		else {
			t
		}
	}
}

pub fn (list []Type) offset(off u32) []Type {
	mut out := []Type{cap: list.len}
	for t in list {
		out << t.offset(off)
	}
	return out
}

pub fn (fields []Field) offset(off u32) []Field {
	mut out := []Field{cap: fields.len}
	for field in fields {
		out << Field{
			...field
			type:         field.type.offset(off)
			default_expr: offset_id(field.default_expr, off)
		}
	}
	return out
}

pub fn offset_opt(t ?Type, off u32) ?Type {
	if tt := t {
		return tt.offset(off)
	}
	return none
}

// offset_id offsets a single `ast.ExprId`.
// NOTE: IMPORTANT: must be in sync with `ast.ExprId.offset`!
fn offset_id(id u32, off u32) u32 {
	if id == 0 {
		return 0
	}
	return id + off - 1
}
