$import './test_modules/strconstintermod' as strconstintermod

fn main() {
	assert '==' in strconstintermod.c_ops
	assert '<' in strconstintermod.c_ops
	assert '>' !in strconstintermod.c_ops
}
