module facts

import w.types

@[heap]
pub struct Scope {
pub:
	name string
pub mut:
	objects map[string]types.Object
}

pub fn Scope.new(name string) &Scope {
	assert name != '' // NOTE: maybe should <blank> == global???
	unsafe {
		s := &Scope{
			name: name
		}
		$if trace_facts ? {
			eprintln('> facts(scope:new) "${name}" (${ptr_str(s)})')
		}
		return s
	}
}

pub fn (mut s Scope) merge(src &Scope) ! {
	for src_obj_id, src_object in src.objects {
		if _ := s.objects[src_obj_id] {
			// // TODO: figure out what we do here
			// if s.name.starts_with('global.builtin') {
			// 	return
			// }
			// TODO: this does not work:
			// if obj is types.Var {
			// 	if obj.type is types.FFILib {
			// 		$if trace_facts ? {
			// 			eprintln('> facts(merge) ignoring existing var "${obj.ident}" FFILib "${obj.type.ident()}" (${ptr_str(s)})')
			// 		}
			// 		// s.objects[src_obj_id] = src_object
			// 		// dump(obj)
			// 		return
			// 	}
			// }
			return error('(${@FILE_LINE}) merge failed, entry "${src_obj_id}" already exists in "${s.name}"')
		} else {
			s.objects[src_obj_id] = src_object
		}
	}
}

pub fn (s &Scope) find(ident string) ?types.Object {
	assert ident != ''
	if obj := s.objects[ident] {
		return obj
	}
	return none
}

pub fn (mut s Scope) insert(ident string, obj types.Object) ! {
	assert ident != ''
	if o := s.objects[ident] {
		return error('"${ident}" ${o.type_name().all_after_last('.')} (${o.type().debug()}) already registered in scope "${s.name}" (${ptr_str(s)})')
	}
	$if trace_facts ? {
		extra := match obj {
			types.Type {
				': ${obj.debug()}'
			}
			types.Var {
				': ${obj.type.debug()}'
			}
			else {
				''
			}
		}
		t := obj.type()
		w_type := match t {
			types.TRef { '<*${t.debug()}>' }
			else { t.type_name().all_after_last('.') }
		}

		eprintln('> facts(scope:insert) ${obj.type_name().all_after_last('.')} in "${s.name}" "${ident}" as (${w_type})${extra} (${ptr_str(s)})')
	}
	s.objects[ident] = obj
}

pub fn (mut s Scope) update(ident string, obj types.Object) ! {
	assert ident != ''
	if old_obj := s.objects[ident] {
		assert old_obj.type_name() == obj.type_name() // TODO: should probably be validated much more detailed
		$if trace_facts ? {
			extra := match obj {
				types.Type {
					': ${obj.debug()}'
				}
				types.Var {
					': ${obj.type.debug()}'
				}
				else {
					''
				}
			}
			t := obj.type()
			w_type := match t {
				types.TRef { '<*${t.debug()}>' }
				else { t.type_name().all_after_last('.') }
			}

			eprintln('> facts(scope:update) ${obj.type_name().all_after_last('.')} in "${s.name}" "${ident}" as (${w_type})${extra} (${ptr_str(s)})')
		}
		s.objects[ident] = obj
		return
	}
	return error('"${ident}" ${obj.type_name().all_after_last('.')} (${obj.type().debug()}) not registered in scope "${s.name}" (${ptr_str(s)})')
}
