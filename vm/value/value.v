module value

pub type Value = f64 | int

pub fn (v Value) print() string {
	return v.str().all_after('(').all_before(')')
}

pub fn (v Value) negate() Value {
	return match v {
		int {
			-int(v)
		}
		f64 {
			-f64(v)
		}
	}
}

pub fn (v Value) add(a Value) Value {
	return match v {
		int {
			int(v) + int(a as int)
		}
		f64 {
			f64(v) + f64(a as f64)
		}
	}
}

pub fn (v Value) subtract(a Value) Value {
	return match v {
		int {
			int(v) - int(a as int)
		}
		f64 {
			f64(v) - f64(a as f64)
		}
	}
}

pub fn (v Value) multiply(a Value) Value {
	return match v {
		int {
			int(v) * int(a as int)
		}
		f64 {
			f64(v) * f64(a as f64)
		}
	}
}

pub fn (v Value) divide(a Value) Value {
	return match v {
		int {
			int(v) / int(a as int)
		}
		f64 {
			f64(v) / f64(a as f64)
		}
	}
}
