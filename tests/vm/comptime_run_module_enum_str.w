$import './test_modules/runstrmod' as runstrmod

fn seven() int {
	return 7
}

n :: $run seven()

fn main() {
	assert runstrmod.name(.green) == '.green'
	assert n == 7
}
