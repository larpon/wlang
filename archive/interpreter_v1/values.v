module interpreter_v1

import w
import w.ast
import w.token

pub type Val = ErrorVal
	| BoolVal
	| IntVal
	| Float64Val
	| StringVal
	| IdentVal
	| FnVal
	| StructDeclVal
	| StructVal
	| BreakVal
	| ContinueVal
	| ReturnVal
	| VoidVal

pub type VType = int | f64 | bool | string

pub fn (v Val) string() string {
	return match v {
		ErrorVal {
			v.value.msg()
		}
		BoolVal {
			v.value.str()
		}
		IntVal {
			v.value.str()
		}
		Float64Val {
			'${v.value:0.6f}'
		}
		StringVal {
			v.value
		}
		IdentVal {
			v.value.string()
		}
		FnVal {
			if receiver := v.value.receiver {
				'<fn (${receiver.ident}) ${v.name}>'
			} else {
				'<fn ${v.name}>'
			}
		}
		StructDeclVal {
			'<struct ${v.name}>'
		}
		StructVal {
			v.str()
		}
		BreakVal {
			'<break>'
		}
		ContinueVal {
			'<continue>'
		}
		ReturnVal {
			v.value.string()
		}
		VoidVal {
			'<void>'
		}
	}
}

pub fn (v Val) w() w.Type {
	/*
	unknown
	void
	voidptr
	i8
	i16
	i32
	int
	i64
	isize
	u8
	u16
	u32
	u64
	usize
	f32
	f64
	char
	rune
	bool
	// none
	string
	// array_dynamic
	array_fixed
	// map
	// chan
	// any
	struct
	// generic_inst
	// multi_return
	sum_type
	alias
	enum
	function
	// interface
	// float_literal
	// int_literal
	// aggregate
	// thread
	*/
	return match v {
		ErrorVal, IdentVal, StructDeclVal, BreakVal, ContinueVal, ReturnVal {
			.unknown
		}
		BoolVal {
			.bool
		}
		IntVal {
			.int
		}
		Float64Val {
			.f64
		}
		StringVal {
			.string
		}
		FnVal {
			.function
		}
		StructVal {
			.struct
		}
		VoidVal {
			.void
		}
	}
}

pub fn (mut ip Interpreter) operator(vl Val, kind token.Kind, vr Val) !Val {
	return vl.operator(kind, vr)
}

fn (vl Val) operator(kind token.Kind, vr Val) !Val {
	// Stop / short-circuit logical evaluation chain early if possible
	// See: https://craftinginterpreters.com/control-flow.html#logical-operators
	if kind in [.and, .or] {
		if kind == .or {
			if vl.eq_v(true) {
				return vl
			}
		} else {
			if vl.eq_v(false) {
				return vl
			}
		}
	}

	mut vl_unwrap := vl.unwrap()
	mut vr_unwrap := vr.unwrap()

	// dump(vl_unwrap)
	// dump(vr_unwrap)
	if mut vl_unwrap is StringVal {
		vr_string := match vr_unwrap {
			IntVal, Float64Val, StringVal {
				vr_unwrap.string()
			}
			else {
				''
			}
		}
		if kind == .plus {
			return StringVal{
				value: vl_unwrap.value + vr_string
			}
		} else if kind == .eq {
			return BoolVal{
				value: vl_unwrap.value == vr_string
			}
		}
	}

	if vr_unwrap is IntVal || vr_unwrap is Float64Val {
		if kind == .plus {
			if mut vl_unwrap is IntVal {
				return IntVal{
					value: vl_unwrap.value + vr_unwrap.int()
				}
			} else if mut vl_unwrap is Float64Val {
				return Float64Val{
					value: vl_unwrap.value + vr_unwrap.f64()
				}
			}
		} else if kind == .dash {
			if mut vl_unwrap is IntVal {
				return IntVal{
					value: vl_unwrap.value - vr_unwrap.int()
				}
			} else if mut vl_unwrap is Float64Val {
				return Float64Val{
					value: vl_unwrap.value - vr_unwrap.f64()
				}
			}
		} else if kind == .star {
			if mut vl_unwrap is IntVal {
				return IntVal{
					value: vl_unwrap.value * vr_unwrap.int()
				}
			} else if mut vl_unwrap is Float64Val {
				return Float64Val{
					value: vl_unwrap.value * vr_unwrap.f64()
				}
			}
		} else if kind == .slash {
			if mut vl_unwrap is IntVal {
				return IntVal{
					value: vl_unwrap.value / vr_unwrap.int()
				}
			} else if mut vl_unwrap is Float64Val {
				return Float64Val{
					value: vl_unwrap.value / vr_unwrap.f64()
				}
			}
		} else if kind == .eq { // ==
			if mut vl_unwrap is IntVal {
				return BoolVal{
					value: vl_unwrap.value == vr_unwrap.int()
				}
			} else if mut vl_unwrap is Float64Val {
				return BoolVal{
					value: vl_unwrap.value == vr_unwrap.f64()
				}
			}
		} else if kind == .ne { // !=
			if mut vl_unwrap is IntVal {
				return BoolVal{
					value: vl_unwrap.value != vr_unwrap.int()
				}
			} else if mut vl_unwrap is Float64Val {
				return BoolVal{
					value: vl_unwrap.value != vr_unwrap.f64()
				}
			}
		} else if kind == .lt { // <
			if mut vl_unwrap is IntVal {
				return BoolVal{
					value: vl_unwrap.value < vr_unwrap.int()
				}
			} else if mut vl_unwrap is Float64Val {
				return BoolVal{
					value: vl_unwrap.value < vr_unwrap.f64()
				}
			}
		} else if kind == .gt { // >
			if mut vl_unwrap is IntVal {
				return BoolVal{
					value: vl_unwrap.value > vr_unwrap.int()
				}
			} else if mut vl_unwrap is Float64Val {
				return BoolVal{
					value: vl_unwrap.value > vr_unwrap.f64()
				}
			}
		} else if kind == .le { // <=
			if mut vl_unwrap is IntVal {
				return BoolVal{
					value: vl_unwrap.value <= vr_unwrap.int()
				}
			} else if mut vl_unwrap is Float64Val {
				return BoolVal{
					value: vl_unwrap.value <= vr_unwrap.f64()
				}
			}
		} else if kind == .ge { // >=
			if mut vl_unwrap is IntVal {
				return BoolVal{
					value: vl_unwrap.value >= vr_unwrap.int()
				}
			} else if mut vl_unwrap is Float64Val {
				return BoolVal{
					value: vl_unwrap.value >= vr_unwrap.f64()
				}
			}
		}
	}

	if mut vr_unwrap is BoolVal {
		vr_unwrap_value := vr_unwrap.value
		if kind == .and { // &&
			if mut vl_unwrap is BoolVal {
				return BoolVal{
					value: vl_unwrap.value && vr_unwrap_value
				}
			}
		} else if kind == .or { // ||
			if mut vl_unwrap is BoolVal {
				return BoolVal{
					value: vl_unwrap.value || vr_unwrap_value
				}
			}
		}
	}

	mut vr_str := '${vr_unwrap}'
	if vr is ErrorVal {
		vr_str = 'ERROR: ${vr.value.text}'
	}
	return error('(${@FILE_LINE}) operator "${kind}" could not do "${vl_unwrap.string()} ${kind.str()} ${vr_str}"')
}

pub fn (v Val) prefix(kind token.Kind) !Val {
	if kind == .plus {
		if v is IntVal {
			return IntVal{
				value: 0 + v.int()
			}
		} else if v is Float64Val {
			return Float64Val{
				value: 0 + v.f64()
			}
		}
	} else if kind == .dash {
		if v is IntVal {
			return IntVal{
				value: -v.int()
			}
		} else if v is Float64Val {
			return Float64Val{
				value: -v.f64()
			}
		}
	}
	// mut result_value := ErrorVal{
	// 	value: w.WError{
	// 		text: '(${@FILE_LINE}) could not prefix (${kind} ${v})'
	// 	}
	// }
	// return result_value
	return error('(${@FILE_LINE}) could not prefix (${kind.str()} ${v.string()})')
}

pub fn (v Val) int() int {
	return match v {
		IntVal, Float64Val { v.int() }
		else { 0 }
		// dump(expr)
	}
}

pub fn (v Val) f64() f64 {
	return match v {
		IntVal, Float64Val { v.f64() }
		else { 0 }
	}
}

pub struct ErrorVal {
	value w.WError
}

pub struct BoolVal {
	value bool
}

pub struct IntVal {
	value int
}

pub fn (v IntVal) int() int {
	return v.value
}

pub fn (v IntVal) f64() f64 {
	return f64(v.value)
}

pub struct Float64Val {
	value f64
}

pub fn (v Float64Val) int() int {
	return int(v.value)
}

pub fn (v Float64Val) f64() f64 {
	return v.value
}

pub struct StringVal {
pub:
	value string
}

pub struct IdentVal {
pub:
	name  string
	value Val
}

pub struct FnVal {
pub:
	name  string
	env   &Env = unsafe { nil }
	value ast.FnDeclStmt
}

pub struct StructDeclVal {
pub:
	name  string
	value ast.StructDeclStmt
}

pub struct StructVal {
pub:
	name   string
	ident  string // Struct name
	values map[string]Val
}

// pub fn (mut sv StructVal) set_field(name string, val Val) {
// 	$if debug_env ? {
// 		eprintln('> env setting field "${sv.ident}.${name}" = ${typeof(val).name}(${val.string()})')
// 	}
// 	sv.values[name] = val
// }

pub fn (sv &StructVal) field(name string) !Val {
	return sv.values[name] or {
		return error('(${@FILE_LINE}) no field "${name}" found on struct "${sv.name}"')
	}
}

pub fn (sv StructVal) str() string {
	mut str := '${sv.ident}{\n'
	for field, value in sv.values {
		str += '\t${field}: ' + value.string() + '\n'
	}
	return str + '}'
}

pub struct BreakVal {}

pub struct ContinueVal {}

pub struct ReturnVal {
pub:
	value Val
}

pub struct VoidVal {}

pub fn (v Val) eq_v(vt VType) bool {
	match v {
		ErrorVal, IdentVal, FnVal, StructDeclVal, StructVal, BreakVal, ContinueVal, ReturnVal,
		VoidVal {
			// Kept like this instead of `else` to ensure programmer atleast give all these matches a look
			return false
		}
		BoolVal {
			if vt is bool {
				return v.value == vt
			}
		}
		IntVal {
			if vt is int {
				return v.value == vt
			}
		}
		Float64Val {
			if vt is f64 {
				return v.value == vt
			}
		}
		StringVal {
			if vt is string {
				return v.value == vt
			}
		}
	}
	return false
}

pub fn (v Val) gt_v(vt VType) bool {
	match v {
		IntVal {
			if vt is int {
				return v.value > vt
			}
		}
		Float64Val {
			if vt is f64 {
				return v.value > vt
			}
		}
		else {}
	}
	return false
}

pub fn (v Val) lt_v(vt VType) bool {
	match v {
		IntVal {
			if vt is int {
				return v.value < vt
			}
		}
		Float64Val {
			if vt is f64 {
				return v.value < vt
			}
		}
		else {}
	}
	return false
}

pub fn (v Val) ge_v(vt VType) bool {
	match v {
		IntVal {
			if vt is int {
				return v.value >= vt
			}
		}
		Float64Val {
			if vt is f64 {
				return v.value >= vt
			}
		}
		else {}
	}
	return false
}

pub fn (v Val) le_v(vt VType) bool {
	match v {
		IntVal {
			if vt is int {
				return v.value <= vt
			}
		}
		Float64Val {
			if vt is f64 {
				return v.value <= vt
			}
		}
		else {}
	}
	return false
}

pub fn (v Val) unwrap() Val {
	mut v_unwrap := v
	// If the var itself is an identifier, get it's value (also a var)
	return match mut v_unwrap {
		IdentVal, ReturnVal {
			v_unwrap.value.unwrap()
		}
		else {
			v_unwrap
		}
	}
}
