module interpreter

import w
// import w.ast
import w.token

pub type Value = ErrorValue | IntegerValue | FloatValue | StringValue

pub fn (v Value) string() string {
	return match v {
		ErrorValue { v.value.msg() }
		IntegerValue { v.value.str() }
		FloatValue { v.value.str() }
		StringValue { v.value }
	}
}

pub fn (vl Value) operator(kind token.Kind, vr Value) Value {
	mut result_value := Value(ErrorValue{
		value: w.WError{
			text: '(${@FILE_LINE}) could not do (${vl} ${kind} ${vr})'
		}
	})
	if kind == .plus {
		if vl is IntegerValue {
			return IntegerValue{
				value: vl.value + vr.int()
			}
		} else if vl is FloatValue {
			return FloatValue{
				value: vl.value + vr.f64()
			}
		}
	} else if kind == .dash {
		if vl is IntegerValue {
			return IntegerValue{
				value: vl.value - vr.int()
			}
		} else if vl is FloatValue {
			return FloatValue{
				value: vl.value - vr.f64()
			}
		}
	} else if kind == .star {
		if vl is IntegerValue {
			return IntegerValue{
				value: vl.value * vr.int()
			}
		} else if vl is FloatValue {
			return FloatValue{
				value: vl.value * vr.f64()
			}
		}
	}

	return result_value
}

pub fn (v Value) prefix(kind token.Kind) Value {
	mut result_value := Value(ErrorValue{
		value: w.WError{
			text: '(${@FILE_LINE}) could not prefix (${kind} ${v})'
		}
	})
	if kind == .plus {
		if v is IntegerValue {
			return IntegerValue{
				value: 0 + v.int()
			}
		} else if v is FloatValue {
			return FloatValue{
				value: 0 + v.f64()
			}
		}
	} else if kind == .dash {
		if v is IntegerValue {
			return IntegerValue{
				value: -v.int()
			}
		} else if v is FloatValue {
			return FloatValue{
				value: -v.f64()
			}
		}
	}
	return result_value
}

pub fn (v Value) int() int {
	return match v {
		ErrorValue, IntegerValue, FloatValue, StringValue { v.int() }
	}
}

pub fn (v Value) f64() f64 {
	return match v {
		ErrorValue, IntegerValue, FloatValue, StringValue { v.f64() }
	}
}

pub struct ErrorValue {
	value w.WError
}

pub fn (v ErrorValue) int() int {
	return 0
}

pub fn (v ErrorValue) f64() f64 {
	return 0
}

pub struct IntegerValue {
	value int
}

pub fn (v IntegerValue) int() int {
	return v.value
}

pub fn (v IntegerValue) f64() f64 {
	return f64(v.value)
}

pub struct FloatValue {
	value f64
}

pub fn (v FloatValue) int() int {
	return int(v.value)
}

pub fn (v FloatValue) f64() f64 {
	return v.value
}

pub struct StringValue {
	value string
}

pub fn (v StringValue) int() int {
	return 0
}

pub fn (v StringValue) f64() f64 {
	return 0
}
