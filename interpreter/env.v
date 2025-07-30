module interpreter

pub fn is_valid_env_value(val Val) bool {
	return match val {
		BoolVal, IntVal, Float64Val, StringVal, FnVal {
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

pub fn (mut s Env) set_val(ident string, val Val, meta ?ValMeta) {
	$if debug_env ? {
		eprintln('> env ${ptr_str(s)} setting "${ident}" = ${typeof(val).name}')
	}
	if !is_valid_env_value(val) {
		panic('the value of "${ident}" is not valid to store in the env: ${val}\nCalling code should have handled the value type before it ended up here...')
	}
	s.vals[ident] = ValWrap{
		val:  val
		meta: meta
	}
}

pub fn (s &Env) get_val_meta(ident string) ?ValMeta {
	if val := s.vals[ident] {
		$if debug_env ? {
			eprintln('> env(meta) ${ptr_str(s)} found "${ident}" in env ${ptr_str(s)}...')
		}
		return val.meta
	}
	return none
}

pub fn (s &Env) get_val(ident string) !Val {
	if val := s.vals[ident] {
		$if debug_env ? {
			eprintln('> env ${ptr_str(s)} found "${ident}" in env ${ptr_str(s)}...')
		}
		return val.val
	}
	return error('"${ident}" not found')
}

pub fn (s &Env) lookup_val(ident string) !Val {
	return s.get_val(ident) or {
		mut env := s.parent
		if env != unsafe { nil } {
			return env.lookup_val(ident)
		}
		return error('"${ident}" not found')
	}
}

pub fn (mut s Env) find_env_from_ident(ident string) !&Env {
	if _ := s.vals[ident] {
		return s
	}
	mut env := s.parent
	for env != unsafe { nil } {
		if _ := env.vals[ident] {
			return env
		}
		env = env.parent
	}
	return error('"${ident}" env not found')
}
