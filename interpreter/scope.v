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
	// eprintln('${ptr_str(s)} setting "${ident}" = ${typeof(val).name}')
	s.vals[ident] = val
}

pub fn (s &Scope) get_val(ident string) !Val {
	// eprintln('${ptr_str(s)} looking for "${ident}"...')
	if val := s.vals[ident] {
		return val
	}
	mut scope := s.parent
	if scope != unsafe { nil } {
		return scope.get_val(ident)
	}
	return error('"${ident}" not found')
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
