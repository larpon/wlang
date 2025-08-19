module vm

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

const c_u8_size = sizeof(u8)
const c_u16_size = sizeof(u16)

union U16Bytes {
	value u16
	bytes [c_u16_size]u8
}

fn u16_to_fixed(v u16) [2]u8 {
	u16b := U16Bytes{
		value: v
	}
	return unsafe { u16b.bytes }
}

fn fixed_to_u16(b [2]u8) u16 {
	u16b := U16Bytes{
		bytes: b
	}
	return unsafe { u16b.value }
}

const c_u32_size = sizeof(u32)

union U32Bytes {
	value u32
	bytes [c_u32_size]u8
	// bytes [4]u8
}

fn u32_to_fixed(v u32) [4]u8 {
	u32b := U32Bytes{
		value: v
	}
	return unsafe { u32b.bytes }
}

fn fixed_to_u32(b [4]u8) u32 {
	u32b := U32Bytes{
		bytes: b
	}
	return unsafe { u32b.value }
}

const c_u64_size = sizeof(u64)

union U64Bytes {
	value u64
	bytes [c_u64_size]u8
	// bytes [8]u8
}

fn u64_to_fixed(v u64) [8]u8 {
	u64b := U64Bytes{
		value: v
	}
	return unsafe { u64b.bytes }
}

fn fixed_to_u64(b [8]u8) u64 {
	u64b := U64Bytes{
		bytes: b
	}
	return unsafe { u64b.value }
}
