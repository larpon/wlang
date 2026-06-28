s := ''
for x in ['a', 'b', 'c'] {
	inner := [x, x]
	s = '${s}${inner[0]}${inner[1]}'
}
assert s == 'aabbcc'
println(s)
