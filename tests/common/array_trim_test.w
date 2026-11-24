struct Digits {
	values []u64
}

fn trim_param(a &[]u64, n int) {
	a.trim(n)
}

fn test_array_trim() {
	arr := [1, 2, 3, 4, 5, 6, 7, 8, 9]
	assert arr.len == 9
	arr.trim(9)
	assert arr.len == 9
	assert arr[arr.len - 1] == 9
	arr.trim(7)
	assert arr.len == 7
	assert arr[arr.len - 1] == 7
	arr.trim(2)
	assert arr.len == 2
	assert arr[arr.len - 1] == 2
	assert arr.cap >= 9
	arr.trim(20)
	assert arr.len == 2
	arr.free()
}

fn test_array_trim_param() {
	a := [u64(1), 2, 3]
	trim_param(&a, 1)
	assert a.len == 1
	assert a[0] == 1
	a.free()
}

fn test_array_trim_field() {
	d := Digits{
		values: [u64(4), 5, 6]
	}
	d.values.trim(2)
	assert d.values.len == 2
	assert d.values[1] == 5
	d.values.free()
}
