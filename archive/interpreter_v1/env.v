module interpreter_v1

pub fn is_valid_env_value(val Val) bool {
	return match val {
		BoolVal, IntVal, Float64Val, StringVal, FnVal, StructDeclVal, StructVal {
			true
		}
		else {
			false
		}
	}
}

struct ValWrap {
	val  Val
	meta ?ValMeta
}

@[params]
pub struct ValMeta {
	is_const bool
}

@[noinit]
pub struct Env {
	parent &Env = unsafe { nil }
mut:
	vals map[string]ValWrap
	// labels []string
}

pub fn new_env(parent &Env) &Env {
	unsafe {
		return &Env{
			parent: parent
		}
	}
}

pub fn (mut e Env) set_val(ident string, val Val, meta ?ValMeta) {
	assert ident != ''
	$if debug_env ? {
		eprintln('> env ${ptr_str(e)} setting "${ident}" = ${typeof(val).name}(${val.string()})')
	}
	if !is_valid_env_value(val) {
		panic('the value of "${ident}" is not valid to store in the env: ${val}\nCalling code should have handled the value type before it ended up here...')
	}
	e.vals[ident] = ValWrap{
		val:  val
		meta: meta
	}
}

pub fn (e &Env) get_val_meta(ident string) ?ValMeta {
	if val := e.vals[ident] {
		$if debug_env ? {
			eprintln('> env(meta) ${ptr_str(e)} found "${ident}" in env ${ptr_str(e)}...')
		}
		return val.meta
	}
	return none
}

pub fn (e &Env) get_val(ident string) !Val {
	if val := e.vals[ident] {
		$if debug_env ? {
			eprintln('> env ${ptr_str(e)} found "${ident}" in env ${ptr_str(e)}...')
		}
		return val.val
	}
	return error('"${ident}" not found')
}

pub fn (e &Env) lookup_val(ident string) !Val {
	return e.get_val(ident) or {
		mut env := e.parent
		if env != unsafe { nil } {
			return env.lookup_val(ident)
		}
		return error('"${ident}" not found')
	}
}

pub fn (e &Env) find_env_from_ident(ident string) !&Env {
	if _ := e.vals[ident] {
		return unsafe { e }
	}
	mut env := e.parent
	for env != unsafe { nil } {
		if _ := env.vals[ident] {
			return env
		}
		env = env.parent
	}
	return error('"${ident}" env not found')
}
