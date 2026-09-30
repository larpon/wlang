$import './test_modules/ctpolybox' as ctpolybox
$import './test_modules/ctpolyval' as ctpolyval

fn seven() int {
	return 7
}

n :: $run seven()

fn main() {
	b := ctpolybox.Box{}
	assert b.push_val(ctpolyval.Val{n: 3}) == 3
	assert n == 7
}
