// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module main

import w
import w.facts

fn test_scope_key_id_and_components() {
	mut k := facts.ScopeKey.from_id('global')
	assert k.id() == 'global'
	assert k.components() == 1
	assert k.last() == 'global'
	assert k.last_start() == 0

	k = facts.ScopeKey.from_id('global.main.Foo.bar')
	assert k.id() == 'global.main.Foo.bar'
	assert k.components() == 4
	assert k.last() == 'bar'
	assert k.last_start() == 16
	assert k.id()[k.last_start()..] == 'bar'
}

fn test_scope_key_default() {
	k := facts.ScopeKey.default()
	assert k.id() == '${w.c_global_ident}.${w.c_main_fn_ident}'
	assert k.components() == 2
}

fn test_scope_key_pop_and_drop_last() {
	mut k := facts.ScopeKey.from_id('global.main.fn1.#1')
	assert k.pop() == '#1'
	assert k.id() == 'global.main.fn1'
	k.drop_last()
	assert k.id() == 'global.main'
	assert k.components() == 2
	k.drop_last()
	assert k.id() == 'global'
	assert k.components() == 1
	assert k.pop() == 'global'
	assert k.id() == ''
	assert k.components() == 0
	assert k.last() == ''
}

fn test_scope_key_add() {
	mut k := facts.ScopeKey.from_id('global')
	k.add('mod')
	k.add('Type')
	k.add('method')
	assert k.id() == 'global.mod.Type.method'
	assert k.components() == 4
}

fn test_scope_key_trim() {
	mut k := facts.ScopeKey.from_id('global.main.fn1.#1.#2')
	k.trim(2)
	assert k.id() == 'global.main'
	k.trim(2) // no-op, already 2 components
	assert k.id() == 'global.main'
	k.trim(9) // no-op, fewer components than asked for
	assert k.id() == 'global.main'
	k.trim(0)
	assert k.id() == ''
}

fn test_scope_key_top_level_and_module_id() {
	assert facts.ScopeKey.from_id('global').module_id() == 'global'
	assert facts.ScopeKey.from_id('global.mod').module_id() == 'global.mod'
	assert facts.ScopeKey.from_id('global.mod.fn1.#1').module_id() == 'global.mod'

	assert facts.ScopeKey.from_id('global.mod').top_level_id() == 'global.mod'
	assert facts.ScopeKey.from_id('global.mod.fn1').top_level_id() == 'global.mod.fn1'
	assert facts.ScopeKey.from_id('global.mod.fn1.#1').top_level_id() == 'global.mod.fn1'
	assert facts.ScopeKey.from_id('global.mod.fn1.#1.#2').top_level_id() == 'global.mod.fn1'
}

fn test_str_eq_at() {
	assert w.str_eq_at('global.main.Foo', 12, 'Foo')
	assert !w.str_eq_at('global.main.Foo', 12, 'Fo')
	assert !w.str_eq_at('global.main.Foo', 12, 'Fooo')
	assert !w.str_eq_at('global.main.Foo', 11, 'Foo')
	assert !w.str_eq_at('global.main.Foo', -1, 'Foo')
	assert w.str_eq_at('Foo', 0, 'Foo')
}

fn test_type_ident_at_matches_string_variants() {
	idents := ['Foo', 'foo', 'array', 'context', 'map', 'string', 'rune', 'void', 'any', 'int',
		'u8', 'f64', 'bool', 'char', 'i64', 'isize', '[]int', '#[string]int', '#1', 'for#1', 'main',
		'global', 'iterate', 'unwrap', 'flush', 'bar', 'count', '']
	for ident in idents {
		s := 'global.mod.${ident}'
		start := 'global.mod.'.len
		assert w.is_type_ident_at(s, start) == w.is_type_ident(ident), 'is_type_ident_at "${ident}"'
		assert w.is_type_scope_ident_at(s, start) == w.is_type_scope_ident(ident), 'is_type_scope_ident_at "${ident}"'
		if ident != '' {
			assert w.is_type_ident_at(ident, 0) == w.is_type_ident(ident)
			assert w.is_type_scope_ident_at(ident, 0) == w.is_type_scope_ident(ident)
		}
	}
	assert !w.is_type_ident_at('global', 6)
	assert !w.is_type_scope_ident_at('global', 6)
	assert !w.is_type_ident_at('global', -1)
}
