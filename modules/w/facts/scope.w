// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import strings
$import w

// Scope is one hierarchical scope with its objects
pub struct Scope {
	name    string // full dot separated path, e.g. `global.main.main`
	objects []ObjectRec
	// NOTE: port: `objects` is a `map[string]types.Object` in V
	obj_pos #[string]int // object ident -> position in `objects` + 1
	imports #[string]string // `$import` alias -> module key (`global.<key>`)
	parent  int = -1 // pool index of the `parent_scope_id` scope, `-1` for `global`
	is_type bool // the last segment is a type scope (`w.is_type_scope_ident_at`)
}

// cur_scope_id returns the current scope path, e.g. `global.main.main`.
pub fn (f &Facts) cur_scope_id() string {
	// NOTE: Optimization. Joined path is cached, since it is used more often, than the scope changes.
	if !f.key_dirty {
		return f.key_id
	}
	if f.key.len == 1 {
		f.key_id = f.key[0]
	} else {
		bld := strings.new_builder(64, f.allocator)
		for i, seg in f.key {
			if i > 0 {
				bld.write_byte(u8(46)) // `.`
			}
			bld.write_string(seg)
		}
		joined := bld.clone(f.allocator)
		bld.free()
		f.key_id = f.intern(joined)
	}
	f.key_dirty = false
	return f.key_id
}

// intern returns the pooled copy of scope path `s` and takes ownership of it:
// `s` must be allocated via the facts allocator, a pooled duplicate is freed.
// Interned paths live until `Facts.free`, so storing them anywhere is safe.
pub fn (f &Facts) intern(s string) string {
	if f.owner != nil {
		return f.owner.intern(s)
	}
	pos := f.scope_id_pos[s]
	if pos > 0 {
		sid := f.scope_ids[pos - 1]
		if s.str != sid.str {
			f.allocator.free(s.str)
		}
		return sid
	}
	f.scope_ids << s
	f.scope_id_pos[s] = f.scope_ids.len
	return s
}

pub fn (f &Facts) intern_copy(s string) string {
	if f.owner != nil {
		return f.owner.intern_copy(s)
	}
	if s.len == 0 {
		return s
	}
	pos := f.scope_id_pos[s]
	if pos > 0 {
		return f.scope_ids[pos - 1]
	}
	return f.intern(s.clone(f.allocator))
}

fn (f &Facts) own_object(obj ObjectRec) ObjectRec {
	out := obj
	out.ident = f.intern_copy(obj.ident)
	out.foreign.symbol = f.intern_copy(obj.foreign.symbol)
	out.foreign.lib = f.intern_copy(obj.foreign.lib)
	return out
}

// scope_enter enters a child scope named `segment`.
@[inline]
pub fn (f &Facts) scope_enter(segment string) {
	f.key << segment
	f.key_dirty = true
}

// default_key resets the current scope path to the host's `c_default_key`, `global.main`.
pub fn (f &Facts) default_key() {
	f.key.clear()
	f.key << w.c_global_ident
	f.key << w.c_main_fn_ident
	f.key_dirty = true
}

// set_key makes `scope_id` the current scope path (host's `reset_for_pass(key: ...)`).
pub fn (f &Facts) set_key(path string) {
	scope_id := f.intern(path.clone(f.allocator))
	f.key.clear()
	start := 0
	for i := 0; i <= int(scope_id.len); i++ {
		if i == int(scope_id.len) || scope_id[i] == `.` {
			f.key << w.str_view(scope_id, start, i)
			start = i + 1
		}
	}
	f.key_dirty = true
}

// module_key makes `mod` the module segment of the current scope path (`global.<mod>...`).
pub fn (f &Facts) module_key(mod string) {
	if f.key.len < 2 {
		f.key << mod
	} else {
		f.key[1] = mod
	}
	f.key_dirty = true
}

// scope_leave leaves the current scope.
pub fn (f &Facts) scope_leave() {
	if f.key.len <= 1 {
		panic('Facts.scope_leave: cannot pop the global scope')
	}
	f.key.pop()
	f.key_dirty = true
}

// scope_index returns the pool index of `scope_id`, creating the scope if needed.
pub fn (f &Facts) scope_index(path string) int {
	pos := f.scope_pos[path]
	if pos > 0 {
		return pos - 1
	}
	scope_id := f.intern_copy(path)

	last_dot := last_dot_index(scope_id)
	parent := if last_dot >= 0 { f.scope_index(w.str_view(scope_id, 0, last_dot)) } else { -1 }
	f.scopes << Scope{
		name:    scope_id
		objects: []ObjectRec{cap: 8, @allocator: f.allocator}
		obj_pos: #[string]int{@allocator: f.allocator}
		imports: #[string]string{@allocator: f.allocator}
		parent:  parent
		is_type: last_dot >= 0 && w.is_type_scope_ident_at(scope_id, last_dot + 1)
	}
	f.scope_pos[scope_id] = f.scopes.len
	return f.scopes.len - 1
}

// insert registers `obj` in `scope_id`. Returns `false` when the ident already exists.
pub fn (f &Facts) insert(scope_id string, obj ObjectRec) bool {
	si := f.scope_index(scope_id)
	obj_pos := f.scopes[si].obj_pos
	if obj_pos[obj.ident] > 0 {
		return false
	}
	owned := f.own_object(obj)
	f.scopes[si].objects << owned
	obj_pos[owned.ident] = f.scopes[si].objects.len
	// NOTE: a map write may grow the map, the scope keeps the updated header
	f.scopes[si].obj_pos = obj_pos
	return true
}

// insert_owned is `Fact.insert` but for objects whose strings live as long as the facts.
pub fn (f &Facts) insert_owned(scope_id string, obj ObjectRec) bool {
	si := f.scope_index(scope_id)
	obj_pos := f.scopes[si].obj_pos
	if obj_pos[obj.ident] > 0 {
		return false
	}
	f.scopes[si].objects << obj
	obj_pos[obj.ident] = f.scopes[si].objects.len
	f.scopes[si].obj_pos = obj_pos
	return true
}

// update replaces the object named `obj.ident` in `scope_id`. Returns `false` when absent.
pub fn (f &Facts) update(scope_id string, obj ObjectRec) bool {
	si := f.scope_index(scope_id)
	obj_pos := f.scopes[si].obj_pos
	pos := obj_pos[obj.ident]
	if pos == 0 {
		return false
	}
	f.scopes[si].objects[pos - 1] = f.own_object(obj)
	return true
}

// remove_from_scope deletes the object named `ident` from `scope_id`. Returns `false` when
// absent. The host deletes straight out of `Scope.objects`, which is a map there.
pub fn (f &Facts) remove_from_scope(scope_id string, ident string) bool {
	si := f.scope_pos[scope_id] - 1
	if si < 0 {
		return false
	}
	obj_pos := f.scopes[si].obj_pos
	pos := obj_pos[ident]
	if pos == 0 {
		return false
	}
	f.scopes[si].objects.delete(pos - 1)
	// the objects after the deleted one moved down by one
	obj_pos.clear()
	for j, obj in f.scopes[si].objects {
		obj_pos[obj.ident] = j + 1
	}
	f.scopes[si].obj_pos = obj_pos
	return true
}

// remove_unused_method removes the method `ident` from its struct scope and its own scope `method_scope_id`.
// NOTE: port: the host's `Facts.mark(.unused)` of a method. The pool entry stays, only lookups lose it
pub fn (f &Facts) remove_unused_method(method_scope_id string, ident string) {
	last_dot := last_dot_index(method_scope_id)
	if last_dot < 0 {
		panic('(${@code.file}:${@code.line}) method scope "${method_scope_id}" has no struct scope')
	}
	f.remove_from_scope(w.str_view(method_scope_id, 0, last_dot), ident)
	f.scope_pos.delete(method_scope_id)
}

// ObjRef locates an object in the scope pool; `si < 0` means "not found"
pub struct ObjRef {
	si int = -1 // scope pool index
	oi int = -1 // object index within the scope
}

// found returns `true` when the reference points at an object.
@[inline]
pub fn (r ObjRef) found() bool {
	return r.si >= 0
}

// find_in_scope returns the location of `ident` looked up in exactly `scope_id`.
pub fn (f &Facts) find_in_scope(ident string, scope_id string) ObjRef {
	si := f.scope_pos[scope_id] - 1
	if si < 0 {
		return ObjRef{}
	}
	obj_pos := f.scopes[si].obj_pos
	oi := obj_pos[ident] - 1
	if oi < 0 {
		return ObjRef{}
	}
	return ObjRef{si: si, oi: oi}
}

// object_at returns the object at pool position (`si`, `oi`).
@[inline]
pub fn (f &Facts) object_at(si int, oi int) ObjectRec {
	return f.scopes[si].objects[oi]
}

// last_scope_segment returns the last segment of `scope_id` (`method` of
// `global.mod.Type.method`), the host's `ScopeKey.last()`.
// The result is a view into `scope_id`, valid for as long as it is.
pub fn last_scope_segment(scope_id string) string {
	last_dot := last_dot_index(scope_id)
	if last_dot < 0 {
		return scope_id
	}
	return w.str_view(scope_id, last_dot + 1, int(scope_id.len))
}

// parent_scope_id returns `scope_id` with its last segment removed ('' for `global`).
// The result is a view into `scope_id`, valid for as long as it is.
pub fn parent_scope_id(scope_id string) string {
	last_dot := last_dot_index(scope_id)
	if last_dot < 0 {
		return ''
	}
	return w.str_view(scope_id, 0, last_dot)
}

// last_dot_index returns the byte index of the last `.` in `scope_id`, or `-1` if it has none.
fn last_dot_index(scope_id string) int {
	p := scope_id.str
	i := int(scope_id.len) - 1
	for i >= 0 && p[i] != u8(46) {
		// `.`
		i = i - 1
	}
	return i
}
