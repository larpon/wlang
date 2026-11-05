// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// W supports polymorphic structs, functions and methods.
// `$T` (any UPPERCASE single letter will do) makes functions and types polymorphic.
//
// Basically the compiler "bakes" a concrete copy per type used with `$T`.
//
// You can use `$modify` to accept or reject specific types of instantiations.
// `$modify` is a special type of function body that, among other things, allows for verifying incoming types.
//
// In W the syntax for polymorphic structs is `Type.<$T>`.

fn max(a $T, b $T) $T {
	// Also know that this works with custom comparison operator overloads
	return if a > b { a } else { b }
}

struct Stack.<$T> {
	items []$T
}

// W also supports polymorphic methods

fn (s &Stack.<$T>) push(v $T) {
	s.items << v
}

fn (s &Stack.<$T>) pop() ?$T {
	if s.items.len == 0 {
		return none
	}
	return s.items.pop()
}

fn main() {
	println('${max(3, 7)}'@temp)
	println('${max(2.5, -1.0)}'@temp)
	println('${max(u8(200), u8(100))}'@temp)

	s := Stack.<string>{}
	defer {
		s.items.free()
	}
	s.push('first')
	s.push('second')
	for {
		v :: s.pop() or { break }
		println('popped ${v}'@temp)
	}
}
