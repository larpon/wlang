// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Directed Acyclic Graph
module dag

pub struct Solver {
mut:
	graph    map[string][]string // map[<id>] -> list of dependencies <ids>
	resolved []string
	state    map[string]u8 // 1 = visiting, 2 = visited
}

// set sets 'id' and all its 'dependencies' (also `id`s) to the graph
// pub fn (mut s Solver) set(id string, dependencies []string) {
// 	s.graph[id] = dependencies
// }

// add_once adds 'dependencies' to `id` in the graph, if not already found
pub fn (mut s Solver) add_once(id string, dependencies []string) {
	if dependencies.len == 0 {
		s.add_to(id, dependencies)
		return
	}
	for dependency in dependencies {
		if dependency !in s.graph[id] {
			s.graph[id] << dependency
		}
	}
}

// add_to adds 'dependencies' to `id` in the graph
pub fn (mut s Solver) add_to(id string, dependencies []string) {
	s.graph[id] << dependencies
}

pub fn (mut s Solver) merge(src Solver) ! {
	for id, dependencies in src.graph {
		s.add_once(id, dependencies)
	}
}

// graph returns a copy of the dependency graph.
pub fn (s &Solver) graph() map[string][]string {
	return s.graph.clone()
}

pub fn (mut s Solver) reset() {
	s.graph.clear()
	s.resolved.clear()
	s.state.clear()
}

// free releases the graph and traversal storage.
pub fn (mut s Solver) free() {
	unsafe {
		for _, deps in s.graph {
			deps.free()
		}
		s.graph.free()
		s.resolved.free()
		s.state.free()
	}
}

// reset_traversal resets only the traversal state, keeping the graph intact.
// Use before re-running resolve() on an incrementally-built graph.
pub fn (mut s Solver) reset_traversal() {
	s.resolved.clear()
	s.state.clear()
}

// in_cycle returns `true` if `id` can reach itself through the graph.
pub fn (s &Solver) in_cycle(id string) bool {
	if id !in s.graph {
		return false
	}
	mut seen := map[string]bool{}
	mut stack := s.graph[id].clone()
	defer {
		unsafe {
			// seen.free() // TODO: validate this can be enabled at some point
			free(stack.data)
		}
	}
	for stack.len > 0 {
		node := stack.pop()
		if node == id {
			return true
		}
		if seen[node] {
			continue
		}
		seen[node] = true
		stack << s.graph[node]
	}
	return false
}

@[params]
pub struct ResolveConfig {
pub:
	allow_cyclic bool
	visit_first  []string
}

// resolve calculates the order of ids.
// resolve errors on graph cycles, unless `allow_cyclic` is set.
pub fn (mut s Solver) resolve(config ResolveConfig) ![]string {
	for node in config.visit_first {
		if node in s.graph {
			s.visit(node, config.allow_cyclic)!
		}
	}
	for node, _ in s.graph {
		s.visit(node, config.allow_cyclic)!
	}

	return s.resolved
}

// visit visits each node in the graph recursively.
fn (mut s Solver) visit(node string, allow_cyclic bool) ! {
	st := s.state[node]
	if st == 2 {
		return
	} else if st == 1 {
		if allow_cyclic {
			return
		}
		return error('circular dependency detected at: ${node}')
	}
	s.state[node] = 1

	deps := s.graph[node]
	for dep in deps {
		s.visit(dep, allow_cyclic)!
	}

	s.state[node] = 2
	s.resolved << node
}
