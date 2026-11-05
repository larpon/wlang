$import cmp

fn test_nan_and_inf_comparisons() {
	nan := f64(0.0) / f64(0.0)
	one := 1.0

	assert !(nan < one)
	assert !(nan <= one)
	assert !(nan > one)
	assert !(nan >= one)

	assert !(one < nan)
	assert !(one <= nan)
	assert !(one > nan)
	assert !(one >= nan)

	assert !(nan <= nan)
	assert !(nan >= nan)
	assert !(nan == nan)
	assert nan != nan

	n32 :: f32(0.0) / f32(0.0)
	assert !(n32 <= f32(1.0))
	assert !(n32 >= f32(1.0))
	assert !(nan <= 1)
	assert !(nan >= 1)

	assert !cmp.le(nan, one)
	assert !cmp.ge(nan, one)

	assert 1.0 <= 1.0
	assert 1.0 >= 1.0
	assert !(2.0 <= 1.0)
	assert 1 <= 2
	assert 2 >= 2
	assert !(3 <= 2)
	assert u8(1) <= u8(1)
	assert i64(-3) <= i64(-2)
	assert !(-1 >= 0)

	inf :: 1.0 / f64(0.0)
	assert inf >= 1.0
	assert -inf <= 1.0
	assert inf <= inf
}
