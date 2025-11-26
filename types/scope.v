module types

@[heap]
pub struct Scope {
pub:
	name string
pub mut:
	objects map[string]Object
}

pub fn Scope.new(name string) &Scope {
	assert name != '' // NOTE: maybe should <blank> == global???
	unsafe {
		s := &Scope{
			name: name
		}
		return s
	}
}

pub fn (s &Scope) find(ident string) ?Object {
	assert ident != ''
	if obj := s.objects[ident] {
		return obj
	}
	return none
}

pub fn (mut s Scope) insert(ident string, obj Object) ! {
	assert ident != ''
	if o := s.objects[ident] {
		return error('"${ident}" ${o.type_name().all_after_last('.')} (${o.type().w()}) already registered in scope "${s.name}" (${ptr_str(s)})')
	}
	$if trace_scope ? || trace_facts ? {
		eprintln('> scope "${s.name}" (${ptr_str(s)}) registered "${ident}" as ${obj.type_name().all_after_last('.')}(${obj.type().w()})')
	}
	s.objects[ident] = obj
}

pub fn (mut s Scope) update(ident string, obj Object) ! {
	assert ident != ''
	if _ := s.objects[ident] {
		$if trace_scope ? || trace_facts ? {
			eprintln('> scope "${s.name}" (${ptr_str(s)}) updated "${ident}" ${obj.type_name().all_after_last('.')}(${obj.type().w()})')
		}
		s.objects[ident] = obj
		return
	}
	return error('"${ident}" ${obj.type_name().all_after_last('.')} (${obj.type().w()}) not registered in scope "${s.name}" (${ptr_str(s)})')
}

pub fn (s &Scope) eprint() {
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
