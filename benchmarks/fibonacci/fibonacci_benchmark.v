// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
const iterations = 32

fn fib(n int) int {
	if n <= 1 {
		return n
	}
	return fib(n - 2) + fib(n - 1)
}

for i := 0; i < iterations; i++ {
	n := fib(i)
	println(n)
}
