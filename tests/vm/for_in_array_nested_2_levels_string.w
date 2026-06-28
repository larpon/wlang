s := ''
for x in ['a', 'b'] {
	for y in ['1', '2'] {
		inner := [x, y, '${x}${y}']
		s = '${s}${inner[0]}${inner[1]}${inner[2]}'
	}
}
assert s == 'a1a1a2a2b1b1b2b2'
println(s)
