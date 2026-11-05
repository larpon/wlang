struct Tune {
	speed f32
	drag  f32
}

fn parse(s string) !f32 {
	if s == 'nan' {
		return error('not a number')
	}
	return f32(1.0)
}

fn slen(s string) int {
	return int(s.len)
}

fn test_comptime_for_call_or_block_string_inter() {
	count := 0
	$for f in $typeof(Tune).fields {
		v :: parse('nan') or {
			assert slen('bad ${f.name}') > 4
			f32(0.0)
		}
		assert v == f32(0.0)
		count = count + 1
	}
	assert count == 2
}
