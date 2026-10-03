$import '../polymethodmod' as polymethodmod
$import '../polymethodgen' as polymethodgen

// hex_of calls the polymethod `hex` from inside another module
pub fn hex_of() string {
	g := &polymethodgen.Gen{}
	return g.hex()
}

// fn_hex calls the module fn `hex`
pub fn fn_hex() string {
	return polymethodmod.hex(3)
}
