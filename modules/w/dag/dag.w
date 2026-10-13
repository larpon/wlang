// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Directed Acyclic Graph
$import mem

pub struct Solver {
	graph     #[string][]string // map[<id>] -> list of dependencies <ids>
	resolved  []string
	state     #[string]u8 // 1 = visiting, 2 = visited
	allocator mem.Allocator // the port's own: backs the graph entries
}

// make returns a `Solver` allocating via `allocator`.
pub fn make(allocator mem.Allocator) Solver {
	return Solver{
		graph:     #[string][]string{@allocator: allocator}
		resolved:  []string{@allocator: allocator}
		state:     #[string]u8{@allocator: allocator}
		allocator: allocator
	}
}

// free frees the solver's graph, its dependency lists and the resolve state.
pub fn (s &Solver) free() {
	for id, deps in s.graph {
		for _, dep in deps {
			s.allocator.free(dep.str)
		}
		deps.free()
		s.allocator.free(id.str)
	}
	s.graph.free()
	s.resolved.free()
	s.state.free()
}

// add_once adds 'dependencies' to `id` in the graph, if not already found
// NOTE: the port's solver stores copies of `id` and `dependencies` (allocated via `allocator`),
// the host's strings are garbage collected.
pub fn (s &Solver) add_once(id string, dependencies []string) {
	if dependencies.len == 0 {
		s.add_to(id, dependencies)
		return
	}
	if id !in s.graph {
		s.graph[id.clone(s.allocator)] = []string{@allocator: s.allocator}
	}
	for _, dependency in dependencies {
		cur := s.graph[id]
		if dependency !in cur {
			s.graph[id] << dependency.clone(s.allocator)
		}
	}
}

// merge adds the graph of `src` to `s`.
pub fn (s &Solver) merge(src Solver) {
	for id, dependencies in src.graph {
		s.add_once(id, dependencies)
	}
}

// add_to adds 'dependencies' to `id` in the graph
pub fn (s &Solver) add_to(id string, dependencies []string) {
	if id !in s.graph {
		s.graph[id.clone(s.allocator)] = []string{@allocator: s.allocator}
	}
	for _, dependency in dependencies {
		s.graph[id] << dependency.clone(s.allocator)
	}
}

// reset_traversal clears the resolve state, so `resolve` can run again.
pub fn (s &Solver) reset_traversal() {
	s.resolved.clear()
	s.state.clear()
}

// in_cycle returns `true` if `id` can reach itself through the graph.
pub fn (s &Solver) in_cycle(id string) bool {
	if id !in s.graph {
		return false
	}
	al := context.@allocator
	seen := #[string]bool{@allocator: al}
	stack := s.graph[id].clone(al)
	defer {
		seen.free()
		stack.free()
	}
	for stack.len > 0 {
		node := stack.pop()
		if node == id {
			return true
		}
		if node in seen {
			continue
		}
		seen[node] = true
		if node in s.graph {
			for _, dep in s.graph[node] {
				stack << dep
			}
		}
	}
	return false
}

@[params]
pub struct ResolveConfig {
	allow_cyclic bool
	visit_first  []string
}

// resolve calculates the order of ids.
// resolve errors on graph cycles, unless `allow_cyclic` is set.
pub fn (s &Solver) resolve(config ResolveConfig) ![]string {
	for _, node in config.visit_first {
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
fn (s &Solver) visit(node string, allow_cyclic bool) ! {
	st := s.state[node]
	if st == u8(2) {
		return
	} else if st == u8(1) {
		if allow_cyclic {
			return
		}
		return error('circular dependency detected at: ${node}'@error)
	}
	s.state[node] = u8(1)

	deps := s.graph[node]
	for _, dep in deps {
		s.visit(dep, allow_cyclic)!
	}

	s.state[node] = u8(2)
	s.resolved << node
}
