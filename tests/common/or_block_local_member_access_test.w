struct Tune {
	speed f32
	drag  f32
}

struct Info {
	name string
}

fn parse(s string) !f32 {
	if s == 'nan' {
		return error('not a number')
	}
	return f32(1.0)
}

fn fallback() f32 {
	return parse('nan') or {
		msg :: 'bad'
		assert msg.len == 3
		f32(4.0)
	}
}

fn test_or_block_local_member_access() {
	v :: parse('nan') or {
		msg := 'bad value'
		assert msg.len == 9
		f32(0.0)
	}
	assert v == f32(0.0)

	nested :: parse('nan') or {
		info :: Info{
			name: 'x'
		}
		assert info.name.len == 1
		parse('nan') or {
			inner :: 'deep'
			assert inner.len == 4
			f32(2.0)
		}
	}
	assert nested == f32(2.0)

	assert fallback() == f32(4.0)

	$for f in $typeof(Tune).fields {
		w :: parse('nan') or {
			msg :: 'bad ${f.name}'
			assert msg.len > 4
			f32(0.0)
		}
		assert w == f32(0.0)
	}
}
