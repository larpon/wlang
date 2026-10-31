defer {
	println('deferred')
}
xs := [1, 2]
m := #{'a': xs[1]}
s := 'x${xs[0]}'
assert xs == [1, 2]
assert m['a'] == 2
assert s == 'x1'
