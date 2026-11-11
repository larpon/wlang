$test {
	backends: vm, jit // TODO: C backend has no capturing closures
}

// GOAL 1
new_adder_1 :: fn(a int) fn (int) int {
	adder :: fn [a](b int) int {
		return a + b
	}
	return adder
}

add_two_1 :: new_adder_1(2)
assert add_two_1(3) == 5

// P 2
o_2 :: fn(a int) int {
	f :: fn [a](b int) int {
		return a + b
	}
	return f(2)
}

assert o_2(1) == 3

// P 3
new_closure_3 :: fn(a int) fn () int {
	return fn [a]() {
		return a
	}
}

closure_3 :: new_closure_3(99)
assert closure_3() == 99

// P 4
new_adder_4 :: fn(a int, b int) fn (int) int {
	return fn [a, b] v(c int) int {
		return a + b + c
	}
}

adder_4 :: new_adder_4(1, 2)
assert adder_4(8) == 11

// P 5
assert fn(a int) fn (int) fn (int) int {
	return fn [a](b int) fn (int) int {
		return fn [a, b](c int) int {
			return a + b + c
		}
	}
}(1)(2)(3) == 6

// P 6
new_adder_outer_6 :: fn(a int, b int) fn (int) fn (int) int {
	c :: a + b
	return fn [c](d int) fn (int) int {
		e :: d + c
		return fn [e](f int) {
			return e + f
		}
	}
}

new_adder_inner_6 :: new_adder_outer_6(1, 2)
adder_6 :: new_adder_inner_6(3)
assert adder_6(8) == 14

// GOAL 2
a_7 :: 1
b_7 :: 2

first_local_7 :: fn() fn () int {
	c :: 3
	d :: 4
	v :: a_7 + b_7 + c + d
	second_local :: fn [c, d]() int {
		e :: 5
		f :: 6
		return a_7 + b_7 + c + d + e + f
	}
	return second_local
}

assert first_local_7()() == 21

// P 8
new_adder_8 :: fn(a int, b int) fn (int) int {
	c :: a + b
	return fn [c](d int) {
		return c + d
	}
}

adder_8 :: new_adder_8(1, 2)
assert adder_8(8) == 11

// P 9
new_adder_outer_9 :: fn(a int, b int) fn (int) fn (int) int {
	c :: a + b
	return fn [c](d int) fn (int) int {
		e :: d + c
		return fn [e](f int) {
			return e + f
		}
	}
}

new_adder_inner_9 :: new_adder_outer_9(1, 2)
adder_9 :: new_adder_inner_9(3)
assert adder_9(8) == 14

// P 10
a_10 :: 1

new_adder_outer_10 :: fn(b int) fn (int) fn (int) int {
	return fn [b](c int) fn (int) int {
		return fn [b, c](d int) int {
			return a_10 + b + c + d
		}
	}
}

new_adder_inner_10 :: new_adder_outer_10(2)
adder_10 :: new_adder_inner_10(3)
assert adder_10(8) == 14

// P 11
new_closure_11 :: fn(a int, b int) fn () int {
	one :: fn [a]() int {
		return a
	}
	two :: fn [b]() int {
		return b
	}
	return fn [one, two]() int {
		return one() + two()
	}
}

closure_11 :: new_closure_11(9, 90)
assert closure_11() == 99
