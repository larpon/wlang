fn main() {
	x := 'tr'
	y := '${x}ue'
	assert y.bool()
	assert 'true'.bool()
	assert !'nope'.bool()
	assert !''.bool()
	println('${y.bool()} ${'nope'.bool()}')
}
