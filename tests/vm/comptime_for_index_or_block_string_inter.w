struct Tune {
	speed f32
	drag  f32
}

fn slen(s string) int {
	return int(s.len)
}

fn main() {
	m := #[string]int{}
	m['speed'] = 1
	total := 0
	$for f in $typeof(Tune).fields {
		v := m[f.name] or {
			assert slen('missing ${f.name}') > 7
			0
		}
		total = total + v
	}
	assert total == 1
}
