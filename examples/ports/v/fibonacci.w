// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package.
// Ported from V to W, see examples/ports/v/LICENSE for the V source code license.
//
// V / W differences:
//  - V's top-level `const args = arguments()` is local in W
//    (W's `::` consts are evaluated at *compile time*, but `arguments()` is a *runtime* call).
//  - V oddity of printing last `-6246583658587674878` if `[rank] == 92` is kept :)

// This program displays the fibonacci sequence
fn main() {
	args :: arguments()
	// Check for user input
	if args.len != 2 {
		println('usage: fibonacci [rank]')
		return
	}
	// Parse first argument and cast it to int
	stop :: args[1].int()
	// Can only calculate correctly until rank 92
	if stop > 92 {
		println('rank must be 92 or less')
		return
	}
	// Three consecutive terms of the sequence
	a := i64(0)
	b := i64(0)
	c := i64(1)
	println(a + b + c)
	for _ in 0..stop {
		// Set a and b to the next term
		a = b
		b = c
		// Compute the new term
		c = a + b
		// Print the new term
		println(c)
	}
}
