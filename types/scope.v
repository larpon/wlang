module types

@[heap]
pub struct Scope {
pub:
	// parent &Scope = unsafe { nil }
	name string
pub mut:
	objects map[string]Object
}

pub fn Scope.new(name string) &Scope {
	unsafe {
		s := &Scope{
			name: name
		}
		return s
	}
}

// pub fn Scope.new(name string, parent &Scope) &Scope {
// 	unsafe {
// 		s := &Scope{
// 			name:   name
// 			parent: parent
// 		}
// 		p_name := if parent != nil { parent.name } else { '<none>' }
// 		eprintln('> new scope "${p_name}" -> "${name}" (${ptr_str(s)})')
// 		return s
// 	}
// }
//
// pub fn (s &Scope) lookup(name string) &Scope {
// 	if s.name == name {
// 		return s
// 	}
// 	mut scope := s.parent
// 	if scope != unsafe { nil } {
// 		return scope.lookup(name)
// 	}
// 	return unsafe { nil }
// }
//
pub fn (s &Scope) find(ident string) ?Object {
	if obj := s.objects[ident] {
		return obj
	}
	return none
}

// pub fn (mut s Scope) find_parent(ident string) ?Object {
// 	mut scope := unsafe { s }
// 	for ; scope != unsafe { nil }; scope = scope.parent {
// 		if obj := scope.find(ident) {
// 			return obj
// 		}
// 	}
// 	return none
// }
//
// pub fn (mut s Scope) lookup_parent_with_scope(ident string) ?(&Scope, Object) {
// 	mut scope := unsafe { s }
// 	for ; scope != unsafe { nil }; scope = scope.parent {
// 		if obj := scope.lookup(ident) {
// 			return scope, obj
// 		}
// 	}
// 	return none
// }

pub fn (mut s Scope) insert(ident string, obj Object) ! {
	if o := s.objects[ident] {
		return error('"${ident}" ${o.type_name().all_after_last('.')} (${o.type().w()}) already registered in scope "${s.name}" (${ptr_str(s)})')
	}
	eprintln('> registered "${ident}" ${obj.type_name().all_after_last('.')} (${obj.type().w()}) in scope "${s.name}" (${ptr_str(s)})')
	s.objects[ident] = obj
}

pub fn (s &Scope) print() {
	eprintln('> Scope ${ptr_str(s)}')
	for ident, obj in s.objects {
		eprintln(' * ${ident}: ${obj.type()}')
	}
}

pub fn (obj &Object) type() Type {
	return match obj {
		Fn {
			obj.signature
		}
		Var {
			obj.type
		}
		Type {
			obj
		}
	}
}
