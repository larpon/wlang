module vm

type Nil = u8

const c_nil = Nil(`\0`)

pub type Value = Nil | f64 | int | bool | string | Fn | Closure | Struct | []Value | Map

pub struct Fn {
pub mut:
	arity      int // aka. "number of parameters the function expects"
	chunk      Chunk
	name       string
	num_locals int
}

pub struct Closure {
pub mut:
	fun  Fn
	free []Value
}

pub enum FnType {
	function
	script
}

// pub fn make_fn() Fn {
// 	return Fn{}
// }

pub struct Struct {
}

pub struct Map {
mut:
	m map[string]Value
}

pub fn Map.create(values ...Value) Map {
	assert values.len % 2 == 0
	mut m := Map{}
	for i := 0; i < values.len; i += 2 {
		m.set(values[i], values[i + 1])
	}
	return m
}

pub fn (mut m Map) set(key Value, value Value) {
	m.m[key.string()] = value
}

pub fn (m &Map) get(key Value) !Value {
	return m.m[key.string()] or { return error('Map.get(${key.string()}) not found') }
}

pub fn (m &Map) len() int {
	return m.m.len
}

pub enum Kind as u8 {
	nil
	number
	bool
	string
	function
	closure
	struct
	array
	map
}

pub fn (v Value) string() string {
	if v is Fn {
		return '<fn ${v.name}/${v.arity}>'
	}
	if v is Closure {
		return '<closure ${v.fun.name}[${v.free.len}]/${v.fun.arity}>'
	}
	if v is Nil {
		return '<NIL>'
	}
	return v.literal().all_after("'").all_before("'")
}

pub fn (v Value) literal() string {
	if v is Fn {
		return '<fn ${v.name}/${v.arity}>'
	}
	if v is Closure {
		return '<closure ${v.fun.name}[${v.free.len}]/${v.fun.arity}>'
	}
	if v is Nil {
		return '<NIL>'
	}
	return v.str().all_after('(').all_before(')')
}

pub fn (v Value) kind() Kind {
	return match v {
		f64, int {
			Kind.number
		}
		bool {
			Kind.bool
		}
		string {
			Kind.string
		}
		Fn {
			Kind.function
		}
		Closure {
			Kind.closure
		}
		Struct {
			Kind.struct
		}
		[]Value {
			Kind.array
		}
		Map {
			Kind.map
		}
		Nil {
			Kind.nil
		}
	}
}

pub fn (v Value) not() Value {
	return match v {
		bool {
			!bool(v)
		}
		else {
			panic('(${@FILE_LINE}) Value.not can not (! flip) non-bool value "${v.literal()}"')
		}
	}
}

pub fn (v Value) negate() Value {
	return match v {
		int {
			-int(v)
		}
		f64 {
			-f64(v)
		}
		else {
			panic('(${@FILE_LINE}) Value.negate can not negate "${v.literal()}"')
		}
	}
}

pub fn (v Value) eq(a Value) Value {
	match v {
		bool {
			if a is bool {
				return v == a
			}
		}
		int {
			if a is int {
				return v == a
			}
		}
		f64 {
			if a is f64 {
				return v == a
			}
		}
		string {
			if a is string {
				return v == a
			}
		}
		Struct {
			panic('Struct == Struct not implemented')
		}
		[]Value {
			if a is []Value {
				if v.len != a.len {
					return false
				}
				if v.len > 0 && a.len > 0 {
					if v[0].kind() != a[0].kind() {
						return false
					}
				}
				for i, val in v {
					res_val := val.eq(a[i] or { return false })
					if res_val !is bool {
						return false
					}
					res := res_val as bool
					if !res {
						return false
					}
				}
				return true
			}
			return false
		}
		Map {
			if a is Map {
				if v.len() != a.len() {
					return false
				}
				for key, value in v.m {
					res_val := a.m[key] or { return false }.eq(value)
					if res_val !is bool {
						return false
					}
					res := res_val as bool
					if !res {
						return false
					}
				}
				return true
			}
			return false
		}
		Fn {
			panic('Fn == Fn not implemented')
		}
		Closure {
			panic('Closure == Closure not implemented')
		}
		Nil {
			if a is Nil {
				return true
			}
		}
	}
	return false
}

pub fn (v Value) lt(a Value) Value {
	match a {
		f64, int {}
		else {
			panic('(${@FILE_LINE}) Value.lt(a) can not do "${v.literal()}" < "${a.literal()}"')
		}
	}
	match v {
		bool {
			panic('(${@FILE_LINE}) Value.lt can not do "bool" < "${a.literal()}"')
		}
		int {
			if a is int {
				return v < a
			}
			if a is f64 {
				return v < a
			}
		}
		f64 {
			if a is f64 {
				return v < a
			}
			if a is int {
				return v < a
			}
		}
		string {
			panic('string < string not decided (str.len < str.len??)')
		}
		Struct {
			panic('Struct < Struct not possible')
		}
		[]Value {
			panic('[]Value < Array not possible')
		}
		Map {
			panic('Map < Map not possible')
		}
		Fn {
			panic('Fn < Fn not possible')
		}
		Closure {
			panic('Closure < Closure not possible')
		}
		Nil {
			panic('NIL < NIL not possible')
		}
	}
	return false
}

pub fn (v Value) gt(a Value) Value {
	match a {
		f64, int {}
		else {
			panic('(${@FILE_LINE}) Value.lt(a) can not do "${v.literal()}" > "${a.literal()}"')
		}
	}
	match v {
		bool {
			panic('(${@FILE_LINE}) Value.lt can not do "bool" > "${a.literal()}"')
		}
		int {
			if a is int {
				return v > a
			}
			if a is f64 {
				return v > a
			}
		}
		f64 {
			if a is f64 {
				return v > a
			}
			if a is int {
				return v > a
			}
		}
		string {
			panic('string > string not decided (str.len > str.len??)')
		}
		Struct {
			panic('Struct > Struct not possible')
		}
		[]Value {
			panic('[]Value > Array not possible')
		}
		Map {
			panic('Map > Map not possible')
		}
		Fn {
			panic('Fn > Fn not possible')
		}
		Closure {
			panic('Closure > Closure not possible')
		}
		Nil {
			panic('NIL > NIL not possible')
		}
	}
	return false
}

pub fn (v Value) add(a Value) Value {
	if v !is string {
		match a {
			f64, int, string {}
			else {
				panic('(${@FILE_LINE}) Value.add can not add (${v.type_name()} + ${a.type_name()}) "${v.literal()}" + "${a.literal()}"')
			}
		}
	}
	return match v {
		int {
			int(v) + int(a as int)
		}
		f64 {
			f64(v) + f64(a as f64)
		}
		string {
			match a {
				string {
					'${v}${a}'
				}
				int {
					'${v}${a}'
				}
				f64 {
					'${v}${a}'
				}
				bool {
					'${v}${a}'
				}
				else {
					panic('(${@FILE_LINE}) string + ${a.type_name()} "${v}" + ${a.literal()} not implemented yet')
				}
			}
		}
		else {
			panic('(${@FILE_LINE}) Value.add can not add (${v.type_name()} + ${a.type_name()}) "${v.literal()}" + "${a.literal()}"')
		}
	}
}

pub fn (v Value) subtract(a Value) Value {
	match a {
		f64, int {}
		else {
			panic('(${@FILE_LINE}) Value.subtract(a) can not subtract (${v.type_name()} - ${a.type_name()}) "${v.literal()}" - "${a.literal()}"')
		}
	}
	return match v {
		int {
			int(v) - int(a as int)
		}
		f64 {
			f64(v) - f64(a as f64)
		}
		else {
			panic('(${@FILE_LINE}) Value.subtract can not subtract (${v.type_name()} - ${a.type_name()}) "${v.literal()}" - "${a.literal()}"')
		}
	}
}

pub fn (v Value) multiply(a Value) Value {
	match a {
		f64, int {}
		else {
			panic('(${@FILE_LINE}) Value.multiply(a) can not multiply (${v.type_name()} * ${a.type_name()}) "${v.literal()}" * "${a.literal()}"')
		}
	}
	return match v {
		int {
			int(v) * int(a as int)
		}
		f64 {
			f64(v) * f64(a as f64)
		}
		else {
			panic('(${@FILE_LINE}) Value.multiply can not multiply (${v.type_name()} * ${a.type_name()}) "${v.literal()}" * "${a.literal()}"')
		}
	}
}

pub fn (v Value) divide(a Value) Value {
	match a {
		f64, int {}
		else {
			panic('(${@FILE_LINE}) Value.divide(a) can not divide (${v.type_name()} / ${a.type_name()}) "${v.literal()}" / "${a.literal()}"')
		}
	}
	return match v {
		int {
			int(v) / int(a as int)
		}
		f64 {
			f64(v) / f64(a as f64)
		}
		else {
			panic('(${@FILE_LINE}) Value.divide can not divide (${v.type_name()} / ${a.type_name()}) "${v.literal()}" / "${a.literal()}"')
		}
	}
}
