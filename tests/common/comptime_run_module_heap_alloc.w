$import './test_modules/point_mod' as point_mod

fn main() {
	result :: $run point_mod.sum_of_new_point()
	println(result.str())
	assert result == 11
}
