// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Directed Acyclic Graph
module dag

pub struct Solver {
mut:
	graph    map[string][]string // map[<id>] -> list of dependencies <ids>
	resolved []string
	visiting map[string]bool
	visited  map[string]bool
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

pub fn (mut s Solver) reset() {
	s.graph.clear()
	s.resolved.clear()
	s.visited.clear()
	s.visiting.clear()
}

// free releases the graph and traversal storage.
pub fn (mut s Solver) free() {
	unsafe {
		for _, deps in s.graph {
			deps.free()
		}
		s.graph.free()
		s.resolved.free()
		s.visiting.free()
		s.visited.free()
	}
}

// reset_traversal resets only the traversal state, keeping the graph intact.
// Use before re-running resolve() on an incrementally-built graph.
pub fn (mut s Solver) reset_traversal() {
	s.resolved.clear()
	s.visited.clear()
	s.visiting.clear()
}

// resolve calculates the order of ids
pub fn (mut s Solver) resolve() ![]string {
	for node, _ in s.graph {
		s.visit(node)!
	}

	return s.resolved
}

// visit visits each node in the graph recursively
fn (mut s Solver) visit(node string) ! {
	if s.visiting[node] {
		return error('circular dependency detected at: ${node}')
	}

	if !s.visited[node] {
		s.visiting[node] = true

		deps := s.graph[node]
		for dep in deps {
			s.visit(dep)!
		}

		s.visiting[node] = false
		s.visited[node] = true
		s.resolved << node
	}
}
