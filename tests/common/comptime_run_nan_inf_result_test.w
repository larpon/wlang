fn nan_value() f64 {
	zero := 0.0
	return zero / zero
}

fn inf_value() f64 {
	zero := 0.0
	return 1.0 / zero
}

fn neg_inf_value() f32 {
	zero := f32(0.0)
	return f32(-1.0) / zero
}

const_nan :: $run nan_value()
const_inf :: $run inf_value()
const_neg_inf :: $run neg_inf_value()

fn test_run_nan_result() {
	assert const_nan != const_nan
	local_nan :: $run nan_value()
	assert local_nan != local_nan
}

fn test_run_inf_result() {
	assert const_inf > 1.0e300
	assert const_neg_inf < -1.0e30
	local_inf :: $run inf_value()
	assert local_inf == const_inf
}
