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

pub fn (mut s Scope) set_val(ident string, var Val) {
	s.vals[ident] = var
}

pub fn (mut s Scope) get_val(ident string) !Val {
	if var := s.vals[ident] {
		return var
	}
	mut scope := s.parent
	for scope != unsafe { nil } {
		if scope_val := scope.vals[ident] {
			return scope_val
		}
		scope = scope.parent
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
