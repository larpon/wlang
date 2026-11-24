// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

fn main() {
	// Arrays and maps are allocated from `context.@allocator` if no explicit `@allocator:` field is provided.
	// They should be freed like any other heap allocated structure in W.

	nums := [5, 3, 8, 1, 9, 2]
	defer {
		nums.free()
	}
	nums << 7 // push / append
	println('nums: ${nums} (len ${nums.len})'@temp)

	squares := []int{len: 5, init: 0}
	defer {
		squares.free()
	}
	for i in 0..squares.len {
		squares[i] = i * i
	}
	println('squares: ${squares}'@temp)

	last :: nums.pop()
	println('popped ${last}, sum of the rest is ${nums.sum()}'@temp)

	// (hash) maps use `#[<key type>]<value type>`
	ages := #[string]int{}
	defer {
		ages.free()
	}
	ages['alice'] = 31
	ages['bob'] = 27
	ages['carol'] = 45
	for name, age in ages {
		println('${name} is ${age}'@temp)
	}
	if 'bob' in ages {
		println('bob is known')
	}
	println('dave: ${ages['dave'] or { -1 }}'@temp)

	// All arrays have built-in methods
	nums.insert(0, 42) // insert `42` at index 0
	nums.delete(1) // remove the element at index 1
	copy := nums.clone() // `clone` allocates, so the copy must be freed too
	defer {
		copy.free()
	}
	copy.clear() // `clear` empties the copy, `nums` is not mutated
	println('nums: ${nums}, the copy has ${copy.len} elements'@temp)

	// All maps have built-in methods
	younger := ages.clone()
	defer {
		younger.free()
	}
	younger.delete('carol')
	println('${younger.len} of ${ages.len} are younger than carol'@temp)

	// User-declared methods on array, fixed-size array and map types are called just like struct methods
	println('sum ${nums.sum()}, largest ${nums.largest()}, oldest ${ages.oldest()}'@temp)
	corners := [4]int{1, 2, 3, 4} // fixed-size array of 4 integers
	println('the corners add up to ${corners.sum()}'@temp)
	nums.append_twice(0) // a method can grow the array it is called on (via the array's appointed allocator)
	println('nums: ${nums}'@temp)
}

// Arrays and maps supports custom methods as well.
// NOTE: The receiver is written `[]int`, and not `&[]int` because arrays and maps are always passed by reference in W!

// sum returns the sum of the elements in `a`.
fn (a []int) sum() int {
	s := 0
	for x in a {
		s += x
	}
	return s
}

// largest returns the largest element in `a`, or `0` if `a` is empty.
fn (a []int) largest() int {
	if a.len == 0 {
		return 0
	}
	m := a[0]
	for x in a {
		if x > m {
			m = x
		}
	}
	return m
}

// append_twice appends `x` to `a` two times.
fn (a &[]int) append_twice(x int) {
	a << x
	a << x
}

// sum returns the sum of the elements in the fixed-size array `a`.
fn (a [4]int) sum() int {
	return a[0] + a[1] + a[2] + a[3]
}

// oldest returns the name with the highest age in `m`.
fn (m #[string]int) oldest() string {
	name := ''
	best := -1
	for k, v in m {
		if v > best {
			best = v
			name = k
		}
	}
	return name
}
