alias BinOp = fn (a int, b int) int

add :: fn(a int, b int) int {
	return a + b
}

mul :: fn(a int, b int) int {
	return a * b
}

sm := #[string]BinOp{}
sm['add'] = add
sm['mul'] = mul

assert sm['add'](2, 3) == 5
assert sm['mul'](4, 5) == 20

g := sm['add']
assert g(10, 20) == 30

assert 'add' in sm
assert 'nope' !in sm
assert sm.len == 2

im := #[int]fn (a int, b int) int{}
im[1] = add
im[2] = mul
assert im[1](6, 7) == 13
assert im[2](6, 7) == 42

fns := []BinOp{}
fns << add
fns << mul
assert fns[0](8, 9) == 17
assert fns[1](3, 3) == 9
h := fns[1]
assert h(5, 5) == 25

assert sm['add'](1, 1).str() == '2'

println('ok')
