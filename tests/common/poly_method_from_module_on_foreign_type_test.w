$import './test_modules/polymethodmod' as polymethodmod
$import './test_modules/polymethodgen' as polymethodgen
$import './test_modules/polymethoduser' as polymethoduser

fn test_poly_method_from_module_on_foreign_type() {
	g := &polymethodgen.Gen{}
	assert g.twice() == 2
	assert g.twice() == 4
	assert polymethodmod.twice_of(g) == 6
	o := &polymethodgen.OwnTwice{}
	assert o.twice() == 42
	assert u16(255).hex() == 'ff'
	assert g.hex() == 'poly'
	assert polymethoduser.hex_of() == 'poly'
	assert polymethoduser.fn_hex() == 'fn 3'
	assert polymethodmod.hex(1) == 'fn 1'
	println('ok')
}
