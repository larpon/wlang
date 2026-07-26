$import './test_modules/polyprobe' as pp

fn main() {
	println(pp.probe(1))
	println(pp.probe('x'))
	println(pp.probe_guarded(2))
	println(pp.probe_guarded('y'))
	println(pp.probe_str(3))
}
