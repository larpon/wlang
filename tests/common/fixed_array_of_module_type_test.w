$import './test_modules/polycmpmod' as polycmpmod

fn test_fixed_array_of_module_type() {
	a := [1]polycmpmod.Pt{init: polycmpmod.Pt{x: 1, y: 2}}
	assert a.len == 1
	assert a[0].x == 1
	assert a[0].y == 2
	b := [2]polycmpmod.Pt{polycmpmod.Pt{x: 3, y: 4}, polycmpmod.Pt{x: 5, y: 6}}
	assert b[1].x == 5
	c := [1]polycmpmod.Color{init: .green}
	assert c[0] == polycmpmod.Color.green
	println('ok')
}
