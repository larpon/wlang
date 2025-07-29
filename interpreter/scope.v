module interpreter

@[noinit]
pub struct Scope {
	parent &Scope = unsafe { nil }
mut:
	vals map[string]Val
	// labels []string
}

pub fn new_scope(parent &Scope) &Scope {
	unsafe {
		return &Scope{
			parent: parent
		}
	}
}

pub fn (mut s Scope) set_val(ident string, val Val) {
	$if debug_scope ? {
		eprintln('> scope ${ptr_str(s)} setting "${ident}" = ${typeof(val).name}')
	}
	s.vals[ident] = val
}

pub fn (s &Scope) get_val(ident string) !Val {
	if val := s.vals[ident] {
		$if debug_scope ? {
			eprintln('> scope ${ptr_str(s)} found "${ident}" in scope ${ptr_str(s)}...')
		}
		return val
	}
	return error('"${ident}" not found')
}

pub fn (s &Scope) lookup_val(ident string) !Val {
	return s.get_val(ident) or {
		mut scope := s.parent
		if scope != unsafe { nil } {
			return scope.lookup_val(ident)
		}
		return error('"${ident}" not found')
	}
}

pub fn (mut s Scope) get_scope(ident string) !&Scope {
	if _ := s.vals[ident] {
		return s
	}
	mut scope := s.parent
	for scope != unsafe { nil } {
		if _ := scope.vals[ident] {
			return scope
		}
		scope = scope.parent
	}
	return error('"${ident}" scope not found')
}
