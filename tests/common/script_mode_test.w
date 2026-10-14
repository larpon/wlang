// `_test.w` file without `test_` fns and no fn main is a script mode test
$import mem

a :: 1
b := 2

fn add(x int, y int) int {
	return x + y
}

p := mem.malloc(16)
assert p != nil
mem.free(p)
b = add(a, b)
assert b == 3
