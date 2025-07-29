module interpreter

@[noinit]
pub struct Env {
	parent &Env = unsafe { nil }
mut:
	vals map[string]Val
	// labels []string
}

pub fn new_env(parent &Env) &Env {
	unsafe {
		return &Env{
			parent: parent
		}
	}
}

pub fn (mut s Env) set_val(ident string, val Val) {
	$if debug_env ? {
		eprintln('> env ${ptr_str(s)} setting "${ident}" = ${typeof(val).name}')
	}
	s.vals[ident] = val
}

pub fn (s &Env) get_val(ident string) !Val {
	if val := s.vals[ident] {
		$if debug_env ? {
			eprintln('> env ${ptr_str(s)} found "${ident}" in env ${ptr_str(s)}...')
		}
		return val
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
