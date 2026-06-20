// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module facts

pub fn (f &Facts) reachable_decls(decl_keys map[string]bool, roots []string) map[string]bool {
	mut adj := map[string][]string{}
	mut seeds := roots.clone()
	for _, t in f.access_table {
		for _, a in t.access {
			f.collect_reach_edge(mut adj, mut seeds, decl_keys, a)
		}
		for a in t.synthetic {
			f.collect_reach_edge(mut adj, mut seeds, decl_keys, a)
		}
	}
	mut reachable := map[string]bool{}
	mut work := seeds.clone()
	for work.len > 0 {
		k := work.pop()
		if reachable[k] {
			continue
		}
		reachable[k] = true
		for callee in adj[k] {
			if !reachable[callee] {
				work << callee
			}
		}
	}
	unsafe {
		adj.free()
		seeds.free()
		work.free()
	}
	return reachable
}

fn (f &Facts) collect_reach_edge(mut adj map[string][]string, mut seeds []string, decl_keys map[string]bool, a Access) {
	if a.target_scope_id == '' || a.target_scope_id !in decl_keys {
		return
	}
	// `.field` / `.enum_value` carry no usage yet
	if a.contrib.references == 0 && a.contrib.rt_calls == 0 {
		return
	}
	src := enclosing_fn_key(a.parent_scope_id, decl_keys)
	if src == '' {
		seeds << a.target_scope_id
	} else {
		adj[src] << a.target_scope_id
	}
}

fn enclosing_fn_key(scope_id string, decl_keys map[string]bool) string {
	mut s := scope_id
	for {
		if s in decl_keys {
			return s
		}
		if !s.contains('.') {
			return ''
		}
		s = s.all_before_last('.')
	}
	return ''
}
