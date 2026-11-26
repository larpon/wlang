// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import strings

fn sum(a int, b int) int {
	total := 0
	for x in [a, b] {
		total += x
	}
	for i, s in ['p', 'q'] {
		total += i + int(s.len)
	}
	return total
}

fn numbers(count int, a mem.Allocator) []int {
	out := []int{cap: count, @allocator: a}
	for i in 0..count {
		out << i
	}
	return out
}

fn main() {
	assert sum(1, 2) == 6
	sb := strings.new_builder(8)
	sb.write_string('abc')
	s := sb.clone()
	assert s == 'abc'
	sb.free()
	context.@allocator.free(s.str)
	arena := mem.make_arena(cap: 256)
	push_context {
		context.@allocator = arena.allocator()
		nums := numbers(4)
		assert nums.len == 4
	}
	arena.free()
	nums := numbers(3)
	assert nums[2] == 2
	nums.free()
	println('ok')
}
