module interpreter

import w
import w.ast
import w.token

pub type Var = ErrorVar
	| BoolVar
	| IntVar
	| Float64Var
	| StringVar
	| IdentVar
	| FnVar
	| BreakVar
	| ContinueVar
	| ReturnVar
	| VoidVar

pub type VType = int | f64 | bool | string

pub fn (v Var) string() string {
	return match v {
		ErrorVar { v.value.msg() }
		BoolVar { v.value.str() }
		IntVar { v.value.str() }
		Float64Var { v.value.str() }
		StringVar { v.value }
		IdentVar { v.value.string() }
		FnVar { '<fn ${v.name}>' }
		BreakVar { '<break>' }
		ContinueVar { '<continue>' }
		ReturnVar { v.value.string() }
		VoidVar { '<void>' }
	}
}

pub fn (mut ip Interpreter) operator(vl Var, kind token.Kind, vr Var) !Var {
	return vl.operator(kind, vr)
}

fn (vl Var) operator(kind token.Kind, vr Var) !Var {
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

	mut vr_unwrap := vr
	// If the var itself is an identifier, get it's value (also a var)
	match mut vr_unwrap {
		IdentVar, ReturnVar {
			vr_unwrap = vr_unwrap.value
		}
		else {}
	}
	match vl {
		IdentVar, ReturnVar {
			return vl.value.operator(kind, vr_unwrap)
		}
		else {}
	}

	if vl is StringVar {
		vr_string := match vr_unwrap {
			IntVar, Float64Var, StringVar {
				vr_unwrap.string()
			}
			else {
				''
			}
		}
		if kind == .plus {
			return StringVar{
				value: vl.value + vr_string
			}
		} else if kind == .eq {
			return BoolVar{
				value: vl.value == vr_string
			}
		}
	}

	if vr_unwrap is IntVar || vr_unwrap is Float64Var {
		if kind == .plus {
			if vl is IntVar {
				return IntVar{
					value: vl.value + vr_unwrap.int()
				}
			} else if vl is Float64Var {
				return Float64Var{
					value: vl.value + vr_unwrap.f64()
				}
			}
		} else if kind == .dash {
			if vl is IntVar {
				return IntVar{
					value: vl.value - vr_unwrap.int()
				}
			} else if vl is Float64Var {
				return Float64Var{
					value: vl.value - vr_unwrap.f64()
				}
			}
		} else if kind == .star {
			if vl is IntVar {
				return IntVar{
					value: vl.value * vr_unwrap.int()
				}
			} else if vl is Float64Var {
				return Float64Var{
					value: vl.value * vr_unwrap.f64()
				}
			}
		} else if kind == .slash {
			if vl is IntVar {
				return IntVar{
					value: vl.value / vr_unwrap.int()
				}
			} else if vl is Float64Var {
				return Float64Var{
					value: vl.value / vr_unwrap.f64()
				}
			}
		} else if kind == .eq { // ==
			if vl is IntVar {
				return BoolVar{
					value: vl.value == vr_unwrap.int()
				}
			} else if vl is Float64Var {
				return BoolVar{
					value: vl.value == vr_unwrap.f64()
				}
			}
		} else if kind == .ne { // !=
			if vl is IntVar {
				return BoolVar{
					value: vl.value != vr_unwrap.int()
				}
			} else if vl is Float64Var {
				return BoolVar{
					value: vl.value != vr_unwrap.f64()
				}
			}
		} else if kind == .lt { // <
			if vl is IntVar {
				return BoolVar{
					value: vl.value < vr_unwrap.int()
				}
			} else if vl is Float64Var {
				return BoolVar{
					value: vl.value < vr_unwrap.f64()
				}
			}
		} else if kind == .gt { // >
			if vl is IntVar {
				return BoolVar{
					value: vl.value > vr_unwrap.int()
				}
			} else if vl is Float64Var {
				return BoolVar{
					value: vl.value > vr_unwrap.f64()
				}
			}
		} else if kind == .le { // <=
			if vl is IntVar {
				return BoolVar{
					value: vl.value <= vr_unwrap.int()
				}
			} else if vl is Float64Var {
				return BoolVar{
					value: vl.value <= vr_unwrap.f64()
				}
			}
		} else if kind == .ge { // >=
			if vl is IntVar {
				return BoolVar{
					value: vl.value >= vr_unwrap.int()
				}
			} else if vl is Float64Var {
				return BoolVar{
					value: vl.value >= vr_unwrap.f64()
				}
			}
		}
	}

	if mut vr_unwrap is BoolVar {
		vr_unwrap_value := vr_unwrap.value
		if kind == .and { // &&
			if vl is BoolVar {
				return BoolVar{
					value: vl.value && vr_unwrap_value
				}
			}
		} else if kind == .or { // ||
			if vl is BoolVar {
				return BoolVar{
					value: vl.value || vr_unwrap_value
				}
			}
		}
	}

	mut vr_str := '${vr_unwrap}'
	if vr is ErrorVar {
		vr_str = 'ERROR: ${vr.value.text}'
	}
	return error('(${@FILE_LINE}) operator "${kind}" could not do "${vl.string()} ${kind.str()} ${vr_str}"')
}

pub fn (v Var) prefix(kind token.Kind) !Var {
	if kind == .plus {
		if v is IntVar {
			return IntVar{
				value: 0 + v.int()
			}
		} else if v is Float64Var {
			return Float64Var{
				value: 0 + v.f64()
			}
		}
	} else if kind == .dash {
		if v is IntVar {
			return IntVar{
				value: -v.int()
			}
		} else if v is Float64Var {
			return Float64Var{
				value: -v.f64()
			}
		}
	}
	// mut result_value := ErrorVar{
	// 	value: w.WError{
	// 		text: '(${@FILE_LINE}) could not prefix (${kind} ${v})'
	// 	}
	// }
	// return result_value
	return error('(${@FILE_LINE}) could not prefix (${kind.str()} ${v.string()})')
}

pub fn (v Var) int() int {
	return match v {
		IntVar, Float64Var { v.int() }
		else { 0 }
		// dump(expr)
	}
}

pub fn (v Var) f64() f64 {
	return match v {
		IntVar, Float64Var { v.f64() }
		else { 0 }
	}
}

pub struct ErrorVar {
	value w.WError
}

pub struct BoolVar {
	value bool
}

pub struct IntVar {
	value int
}

pub fn (v IntVar) int() int {
	return v.value
}

pub fn (v IntVar) f64() f64 {
	return f64(v.value)
}

pub struct Float64Var {
	value f64
}

pub fn (v Float64Var) int() int {
	return int(v.value)
}

pub fn (v Float64Var) f64() f64 {
	return v.value
}

pub struct StringVar {
	value string
}

pub struct IdentVar {
	name  string
	value Var
}

pub struct FnVar {
	name  string
	value ast.FnDeclStmt
}

pub struct BreakVar {}

pub struct ContinueVar {}

pub struct ReturnVar {
	value Var
}

pub struct VoidVar {}

pub fn (v Var) eq_v(vt VType) bool {
	match v {
		ErrorVar, IdentVar, FnVar, BreakVar, ContinueVar, ReturnVar, VoidVar {
			// Kept like this instead of `else` to ensure programmer atleast give all these matches a look
			return false
		}
		BoolVar {
			if vt is bool {
				return v.value == vt
			}
		}
		IntVar {
			if vt is int {
				return v.value == vt
			}
		}
		Float64Var {
			if vt is f64 {
				return v.value == vt
			}
		}
		StringVar {
			if vt is string {
				return v.value == vt
			}
		}
	}
	return false
}

pub fn (v Var) gt_v(vt VType) bool {
	match v {
		IntVar {
			if vt is int {
				return v.value > vt
			}
		}
		Float64Var {
			if vt is f64 {
				return v.value > vt
			}
		}
		else {}
	}
	return false
}

pub fn (v Var) lt_v(vt VType) bool {
	match v {
		IntVar {
			if vt is int {
				return v.value < vt
			}
		}
		Float64Var {
			if vt is f64 {
				return v.value < vt
			}
		}
		else {}
	}
	return false
}

pub fn (v Var) ge_v(vt VType) bool {
	match v {
		IntVar {
			if vt is int {
				return v.value >= vt
			}
		}
		Float64Var {
			if vt is f64 {
				return v.value >= vt
			}
		}
		else {}
	}
	return false
}

pub fn (v Var) le_v(vt VType) bool {
	match v {
		IntVar {
			if vt is int {
				return v.value <= vt
			}
		}
		Float64Var {
			if vt is f64 {
				return v.value <= vt
			}
		}
		else {}
	}
	return false
}
