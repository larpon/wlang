$import archive.lha

fn methods() {
	assert lha.Method.lh0.id() == '-lh0-'
	assert lha.Method.lh5.id() == '-lh5-'
	assert lha.Method.lhd.id() == '-lhd-'
	assert lha.Method.unknown.id() == '-???-'

	assert lha.Method.lh0.dicbit() == 0
	assert lha.Method.lh4.dicbit() == 12
	assert lha.Method.lh5.dicbit() == 13
	assert lha.Method.lh6.dicbit() == 15
	assert lha.Method.lh7.dicbit() == 16
	assert lha.Method.lz5.dicbit() == 12

	assert lha.Method.lh0.is_stored()
	assert lha.Method.lz4.is_stored()
	assert lha.Method.lhd.is_stored()
	assert !lha.Method.lh5.is_stored()

	// Test every LHA / LArc method that supports unpacking / decompressing
	for m in [
		lha.Method.lh0,
		lha.Method.lh1,
		lha.Method.lh2,
		lha.Method.lh3,
		lha.Method.lh4,
		lha.Method.lh5,
		lha.Method.lh6,
		lha.Method.lh7,
		lha.Method.lhd,
		lha.Method.lzs,
		lha.Method.lz4,
		lha.Method.lz5,
	] {
		assert m.is_readable()
	}

	assert lha.Method.pm0.is_readable()
	assert !lha.Method.pm2.is_readable()
	assert !lha.Method.unknown.is_readable()

	for m in [
		lha.Method.lh0,
		lha.Method.lh1,
		lha.Method.lh4,
		lha.Method.lh5,
		lha.Method.lh6,
		lha.Method.lh7,
		lha.Method.lhd,
	] {
		assert m.is_writable()
	}
	assert !lha.Method.lh2.is_writable()
	assert !lha.Method.lz4.is_writable()

	assert lha.Method.lh5.name() == 'lh5 (8 KiB)'
	assert lha.Method.lh0.name() == 'stored'
}

fn ids() {
	for m in [
		lha.Method.lh0,
		lha.Method.lh1,
		lha.Method.lh2,
		lha.Method.lh3,
		lha.Method.lh4,
		lha.Method.lh5,
		lha.Method.lh6,
		lha.Method.lh7,
		lha.Method.lhd,
		lha.Method.lzs,
		lha.Method.lz4,
		lha.Method.lz5,
		lha.Method.pm0,
		lha.Method.pm2,
	] {
		id :: m.id()
		assert lha.method_from_id(&u8(id.str)) == m
	}
	assert lha.method_from_id(&u8('-lh9-'.str)) == lha.Method.unknown
	assert lha.method_from_id(&u8('xlh5-'.str)) == lha.Method.unknown
	assert lha.method_from_id(&u8('-zz0-'.str)) == lha.Method.unknown
}

fn paths() {
	assert lha.is_safe_path('a.txt')
	assert lha.is_safe_path('dir/a.txt')
	assert lha.is_safe_path('a..b/c')
	assert !lha.is_safe_path('')
	assert !lha.is_safe_path('/etc/passwd')
	assert !lha.is_safe_path('../a.txt')
	assert !lha.is_safe_path('dir/../../a.txt')
	assert !lha.is_safe_path('C:/a.txt')
	assert !lha.is_safe_path('DH0:a.txt')
	assert !lha.is_safe_path('\\a.txt')
}

// TODO: turn into a W _test.w
fn main() {
	methods()
	ids()
	paths()
}
