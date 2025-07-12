module interpreter

@[noinit]
pub struct Scope {
	parent &Scope = unsafe { nil }
mut:
	vars map[string]Var
	loop bool
	// labels []string
}

pub fn new_scope(parent &Scope) &Scope {
	unsafe {
		return &Scope{
			parent: parent
		}
	}
}

pub fn (mut s Scope) set(ident string, var Var) {
	s.vars[ident] = var
}

pub fn (mut s Scope) break(level int) ! {
	mut lvl := level
	if lvl == 0 {
		return
	}
	if s.loop == true {
		s.loop = false
		lvl--
		if lvl == 0 {
			return
		}
	}
	mut scope := s.parent
	for scope != unsafe { nil } {
		scope = scope.parent
		return scope.break(lvl)
	}
	return error('break reached root scope without breaking any loops (${lvl} left)')
}

pub fn (mut s Scope) get(ident string) !Var {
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
