// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Port of the host's `facts/reachable.v`. The host's `map[string][]string` adjacency and its
// `mut seeds` are one `&ReachEdges` here: an array field of a by-value struct parameter does not
// grow for the caller.

// ReachEdges is the working state of `reachable_decls`: `adj` maps a declaration to the ones it
// reaches, and `seeds` are the decls reached from outside any declaration.
struct ReachEdges {
	adj   #[string][]string
	seeds []string
}

pub fn (f &Facts) reachable_decls(decl_keys #[string]bool, roots []string) #[string]bool {
	al := f.allocator
	adj := &ReachEdges{
		adj:        #[string][]string{@allocator: al}
		seeds:      []string{@allocator: al}
		@allocator: al
	}
	for _, r in roots {
		adj.seeds << r
	}
	for _, t in f.access_table {
		for _, a in t.access {
			f.collect_reach_edge(adj, decl_keys, a)
		}
		for _, a in t.synthetic {
			f.collect_reach_edge(adj, decl_keys, a)
		}
	}
	reachable := #[string]bool{@allocator: al}
	work := []string{@allocator: al}
	for _, s in adj.seeds {
		work << s
	}
	for work.len > 0 {
		k := work.pop()
		if k in reachable {
			continue
		}
		reachable[k] = true
		if k in adj.adj {
			for _, callee in adj.adj[k] {
				if !(callee in reachable) {
					work << callee
				}
			}
		}
	}
	for _, callees in adj.adj {
		callees.free()
	}
	adj.adj.free()
	adj.seeds.free()
	al.free(adj)
	work.free()
	return reachable
}

fn (f &Facts) collect_reach_edge(adj &ReachEdges, decl_keys #[string]bool, a Access) {
	if a.target_scope_id == '' || !(a.target_scope_id in decl_keys) {
		return
	}
	// `.field` / `.enum_value` has no usage yet
	if a.contrib.references == 0 && a.contrib.rt_calls == 0 {
		return
	}
	src := enclosing_fn_key(a.parent_scope_id, decl_keys)
	if src == '' {
		adj.seeds << a.target_scope_id
	} else {
		if src !in adj.adj {
			adj.adj[src] = []string{@allocator: f.allocator}
		}
		callees := adj.adj[src]
		callees << a.target_scope_id
		adj.adj[src] = callees
	}
}

fn enclosing_fn_key(scope_id string, decl_keys #[string]bool) string {
	s := scope_id
	for {
		if s in decl_keys {
			return s
		}
		if !has_dot(s) {
			return ''
		}
		s = parent_scope_id(s)
	}
	return ''
}
