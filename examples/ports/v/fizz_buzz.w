// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package.
// Ported from V to W, see examples/ports/v/LICENSE for the V source code license.
for n in 1 .. 101 {
	println(match true {
		n % 15 == 0 { 'FizzBuzz' }
		n % 5 == 0 { 'Buzz' }
		n % 3 == 0 { 'Fizz' }
		else { n.str() }
	})
}
