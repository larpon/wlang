$import './pt' as pt

fn main() {
	r :: $run pt.make_sum()
	println(r.str())
	assert r == 11
}
