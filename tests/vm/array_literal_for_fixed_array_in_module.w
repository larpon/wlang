$import './test_modules/fixedarraymod' as fixedarraymod

fn main() {
	q := fixedarraymod.make_quad()
	assert q.octets[0] == 127
	assert q.octets[3] == 1
	println('${q.octets[0]} ${q.octets[3]}')
}
