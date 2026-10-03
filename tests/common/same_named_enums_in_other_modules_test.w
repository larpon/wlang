$import archive.zip
$import archive.lha

fn test_same_named_enums_in_other_modules() {
	assert int(zip.Method.stored) == 0
	assert int(zip.Method.deflate) == 8
	assert int(lha.Method.lh0) == 0
	assert int(lha.Method.lh5) == 5

	assert int(zip.Op.scan) == 0
	assert int(lha.Op.finalize) == 3

	m := lha.Method.lh5
	assert m == lha.Method.lh5
	assert m != lha.Method.lh0

	assert m == .lh5
	assert m != .lh0

	z := zip.Method.deflate
	assert z == .deflate
	assert z != .stored

	o := lha.Op.extract
	assert o == .extract
	assert o != .scan

	println(int(zip.Method.deflate))
	println(int(lha.Method.lh5))
}
