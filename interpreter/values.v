module interpreter

import w
// import w.ast
import w.token

pub type Var = ErrorVar | BoolVar | IntegerVar | FloatVar | StringVar | IdentVar | VoidVar

pub type VType = int | f64 | bool | string

pub fn (v Var) string() string {
	return match v {
		ErrorVar { v.value.msg() }
		BoolVar { v.value.str() }
		IntegerVar { v.value.str() }
		FloatVar { v.value.str() }
		StringVar { v.value }
		IdentVar { v.value.string() }
		VoidVar { '<void>' }
	}
}

pub fn (vl Var) operator(kind token.Kind, vr Var) Var {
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

	mut result_value := ErrorVar{
		value: w.WError{
			text: '(${@FILE_LINE}) could not do (${vl} ${kind} ${vr})'
		}
	}

	mut vr_unwrap := vr
	// If the var is an identifier, get it's value (also a var)
	if mut vr_unwrap is IdentVar {
		vr_unwrap = vr_unwrap.value
	}
	if vl is IdentVar {
		return vl.value.operator(kind, vr_unwrap)
	}

	if vr_unwrap is IntegerVar || vr_unwrap is FloatVar {
		if kind == .plus {
			if vl is IntegerVar {
				return IntegerVar{
					value: vl.value + vr_unwrap.int()
				}
			} else if vl is FloatVar {
				return FloatVar{
					value: vl.value + vr_unwrap.f64()
				}
			}
		} else if kind == .dash {
			if vl is IntegerVar {
				return IntegerVar{
					value: vl.value - vr_unwrap.int()
				}
			} else if vl is FloatVar {
				return FloatVar{
					value: vl.value - vr_unwrap.f64()
				}
			}
		} else if kind == .star {
			if vl is IntegerVar {
				return IntegerVar{
					value: vl.value * vr_unwrap.int()
				}
			} else if vl is FloatVar {
				return FloatVar{
					value: vl.value * vr_unwrap.f64()
				}
			}
		} else if kind == .slash {
			if vl is IntegerVar {
				return IntegerVar{
					value: vl.value / vr_unwrap.int()
				}
			} else if vl is FloatVar {
				return FloatVar{
					value: vl.value / vr_unwrap.f64()
				}
			}
		} else if kind == .eq { // ==
			if vl is IntegerVar {
				return BoolVar{
					value: vl.value == vr_unwrap.int()
				}
			} else if vl is FloatVar {
				return BoolVar{
					value: vl.value == vr_unwrap.f64()
				}
			}
		} else if kind == .lt { // <
			if vl is IntegerVar {
				return BoolVar{
					value: vl.value < vr_unwrap.int()
				}
			} else if vl is FloatVar {
				return BoolVar{
					value: vl.value < vr_unwrap.f64()
				}
			}
		} else if kind == .gt { // >
			if vl is IntegerVar {
				return BoolVar{
					value: vl.value > vr_unwrap.int()
				}
			} else if vl is FloatVar {
				return BoolVar{
					value: vl.value > vr_unwrap.f64()
				}
			}
		} else if kind == .le { // <=
			if vl is IntegerVar {
				return BoolVar{
					value: vl.value <= vr_unwrap.int()
				}
			} else if vl is FloatVar {
				return BoolVar{
					value: vl.value <= vr_unwrap.f64()
				}
			}
		} else if kind == .ge { // >=
			if vl is IntegerVar {
				return BoolVar{
					value: vl.value >= vr_unwrap.int()
				}
			} else if vl is FloatVar {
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
	return result_value
}

pub fn (v Var) prefix(kind token.Kind) Var {
	mut result_value := ErrorVar{
		value: w.WError{
			text: '(${@FILE_LINE}) could not prefix (${kind} ${v})'
		}
	}
	if kind == .plus {
		if v is IntegerVar {
			return IntegerVar{
				value: 0 + v.int()
			}
		} else if v is FloatVar {
			return FloatVar{
				value: 0 + v.f64()
			}
		}
	} else if kind == .dash {
		if v is IntegerVar {
			return IntegerVar{
				value: -v.int()
			}
		} else if v is FloatVar {
			return FloatVar{
				value: -v.f64()
			}
		}
	}
	return result_value
}

pub fn (v Var) int() int {
	return match v {
		IntegerVar, FloatVar { v.int() }
		ErrorVar, BoolVar, StringVar, IdentVar, VoidVar { 0 }
	}
}

pub fn (v Var) f64() f64 {
	return match v {
		IntegerVar, FloatVar { v.f64() }
		ErrorVar, BoolVar, StringVar, IdentVar, VoidVar { 0 }
	}
}

pub struct ErrorVar {
	value w.WError
}

pub struct BoolVar {
	value bool
}

pub struct IntegerVar {
	value int
}

pub fn (v IntegerVar) int() int {
	return v.value
}

pub fn (v IntegerVar) f64() f64 {
	return f64(v.value)
}

pub struct FloatVar {
	value f64
}

pub fn (v FloatVar) int() int {
	return int(v.value)
}

pub fn (v FloatVar) f64() f64 {
	return v.value
}

pub struct StringVar {
	value string
}

pub struct IdentVar {
	name  string
	value Var
}

pub struct VoidVar {}

pub fn (v Var) eq_v(vt VType) bool {
	match v {
		ErrorVar, IdentVar, VoidVar {
			return false
		}
		BoolVar {
			if vt is bool {
				return v.value == vt
			}
			return false
		}
		IntegerVar {
			if vt is int {
				return v.value == vt
			}
			return false
		}
		FloatVar {
			if vt is f64 {
				return v.value == vt
			}
			return false
		}
		StringVar {
			if vt is string {
				return v.value == vt
			}
			return false
		}
	}
	return false
}

pub fn (v Var) gt_v(vt VType) bool {
	match v {
		ErrorVar, BoolVar, StringVar, IdentVar, VoidVar {
			return false
		}
		IntegerVar {
			if vt is int {
				return v.value > vt
			}
			return false
		}
		FloatVar {
			if vt is f64 {
				return v.value > vt
			}
			return false
		}
	}
	return false
}

pub fn (v Var) lt_v(vt VType) bool {
	match v {
		ErrorVar, BoolVar, StringVar, IdentVar, VoidVar {
			return false
		}
		IntegerVar {
			if vt is int {
				return v.value < vt
			}
			return false
		}
		FloatVar {
			if vt is f64 {
				return v.value < vt
			}
			return false
		}
	}
	return false
}

pub fn (v Var) ge_v(vt VType) bool {
	match v {
		ErrorVar, BoolVar, StringVar, IdentVar, VoidVar {
			return false
		}
		IntegerVar {
			if vt is int {
				return v.value >= vt
			}
			return false
		}
		FloatVar {
			if vt is f64 {
				return v.value >= vt
			}
			return false
		}
	}
	return false
}

pub fn (v Var) le_v(vt VType) bool {
	match v {
		ErrorVar, BoolVar, StringVar, IdentVar, VoidVar {
			return false
		}
		IntegerVar {
			if vt is int {
				return v.value <= vt
			}
			return false
		}
		FloatVar {
			if vt is f64 {
				return v.value <= vt
			}
			return false
		}
	}
	return false
}
