fn widened(v $T) $T
$modify {
	ti := $typeof(T)
	if ti.kind == .primitive && ti.is_signed && ti.size < 8 {
		T = i64
	}
	return true
} {
	return v
}

fn elems_name(a $U, b $T) string
$modify {
	T = []U
} {
	return $typeof(T).name
}

fn test_modify_bind_type() {
	x := widened(i32(3))
	assert $typeof(x).name == 'i64'
	assert x == 3
	assert widened(2.5) == 2.5
	assert $typeof(widened(u8(1))).name == 'u8'
	assert elems_name(1, [2]) == '[]int'
}
