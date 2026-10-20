// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module facts

import w
import w.types

@[heap]
pub struct Scope {
pub:
	name string
pub mut:
	objects map[string]types.Object
	imports map[string]string // key: `$import` alias -> module key (`global.<key>`)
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
	for alias, mod_key in src.imports {
		s.imports[alias] = mod_key
	}
	for src_obj_id, src_object in src.objects {
		if existing_obj := s.objects[src_obj_id] {
			// Allow duplicate `$system_library` declarations across `$load`-ed files
			if existing_obj is types.Var && src_object is types.Var {
				if existing_obj.type is types.FFILib && src_object.type is types.FFILib {
					continue
				}
			}
			// Allow duplicate global entries
			if s.name == w.c_global_ident {
				continue
			}
			// NOTE: do not remove. Uncomment this to identify duplicates
			// return error('(${@FILE_LINE}) merge failed, entry "${src_obj_id}" already exists in "${s.name}"')

			// Allow duplicate entries from pre-loaded $load types
			// TODO: validate that existing and source entries are equivalent ("existing == src"?)
			$if todo ? {
				eprintln('TODO: merge duplicate "${src_obj_id}" in scope "${s.name}"')
			}
			continue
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

// insert_var inserts `Var{ident, type}` into `s` (a shortcut helper).
pub fn (mut s Scope) insert_var(ident string, type types.Type) ! {
	s.insert(ident, types.Var{
		ident: ident
		type:  type
	})!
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
