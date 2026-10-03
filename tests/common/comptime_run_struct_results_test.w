struct Orbit {
	distance f64
	period   f32
}

struct Body {
	name   string
	moons  int
	ringed bool
	orbit  Orbit
	tags   [2]string
	mass   u64
}

fn make_body() Body {
	return Body{
		name:   'Saturn'
		moons:  274
		ringed: true
		orbit:  Orbit{distance: 9.54, period: 29.45}
		tags:   ['gas: giant', 'multi\nline']
		mass:   u64(18446744073709551615)
	}
}

fn make_bodies() [3]Body {
	mut_bodies := [3]Body{}
	mut_bodies[0] = Body{name: 'Mercury', orbit: Orbit{distance: 0.39}}
	mut_bodies[1] = make_body()
	mut_bodies[2] = Body{name: 'Ærø ☾', moons: -1, tags: ['', '\0nul']}
	return mut_bodies
}

fn make_grid() [2][3]i8 {
	grid := [2][3]i8{}
	for y in 0..2 {
		for x in 0..3 {
			grid[y][x] = i8(y * 3 + x - 3)
		}
	}
	return grid
}

saturn :: $run make_body()
bodies :: $run make_bodies()
grid :: $run make_grid()

fn test_comptime_run_struct_results() {
	assert saturn.name == 'Saturn'
	assert saturn.moons == 274
	assert saturn.ringed
	assert saturn.orbit.distance == 9.54
	assert saturn.orbit.period == f32(29.45)
	assert saturn.tags[0] == 'gas: giant'
	assert saturn.tags[1] == 'multi\nline'
	assert saturn.mass == u64(18446744073709551615)

	assert bodies.len == 3
	assert bodies[0].name == 'Mercury'
	assert bodies[0].moons == 0
	assert !bodies[0].ringed
	assert bodies[0].orbit.distance == 0.39
	assert bodies[0].tags[1] == ''
	assert bodies[1].name == saturn.name
	assert bodies[1].tags[1] == saturn.tags[1]
	assert bodies[2].name == 'Ærø ☾'
	assert bodies[2].moons == -1
	assert bodies[2].tags[1].len == 4
	assert bodies[2].tags[1][0] == 0

	assert grid[0][0] == -3
	assert grid[1][2] == 2

	total := 0
	for b in bodies {
		total += b.moons
	}
	println('${bodies.len} bodies, ${total} moons, ${saturn.tags[0]}')
}
