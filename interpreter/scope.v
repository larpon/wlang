module interpreter

@[noinit]
pub struct Scope {
	parent &Scope = unsafe { nil }
mut:
	vars map[string]Var
	// labels []string
}

pub fn new_scope(parent &Scope) &Scope {
	unsafe {
		return &Scope{
			parent: parent
		}
	}
}

pub fn (mut s Scope) set_var(ident string, var Var) {
	s.vars[ident] = var
}

pub fn (mut s Scope) get_var(ident string) !Var {
	if var := s.vars[ident] {
		return var
	}
	mut scope := s.parent
	for scope != unsafe { nil } {
		if scope_var := scope.vars[ident] {
			return scope_var
		}
		scope = scope.parent
	}
	return error('"${ident}" not found')
}

pub fn (mut s Scope) get_scope(ident string) !&Scope {
	if _ := s.vars[ident] {
		return s
	}
	mut scope := s.parent
	for scope != unsafe { nil } {
		if _ := scope.vars[ident] {
			return scope
		}
		scope = scope.parent
	}
	return error('"${ident}" scope not found')
}
