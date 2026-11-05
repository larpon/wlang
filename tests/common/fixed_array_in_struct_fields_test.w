fn determine_moons() u8 {
	return 2
}

moons :: $run determine_moons()

struct Planet {
	in_solar_system bool
	moons_1         [moons]f64 // zero/default value
	moons_2         [moons]f64 = [moons]f64{init: -1.0}
}

fn test_fixed_array_in_struct_fields() {
	p :: Planet{in_solar_system: true}
	assert p.in_solar_system == true
	assert p.moons_1.len == 2
	assert p.moons_1[0] == 0.0
	assert p.moons_1[1] == 0.0
	assert p.moons_2.len == 2
	assert p.moons_2[0] == -1.0
	assert p.moons_2[1] == -1.0
}
