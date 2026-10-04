struct Row {
	a int @[hidden; short: x]
	b int
	c int @[hidden]
}

struct Cmds {
	n int
}

@[cmd]
fn (c &Cmds) run() int {
	return c.n
}

fn is_hidden(attrs []string) bool {
	for attr in attrs {
		if attr == 'hidden' {
			return true
		}
	}
	return false
}

fn count_hidden() int {
	n := 0
	$for f in $typeof(Row).fields {
		if is_hidden(f.attributes) {
			n++
		}
	}
	return n
}

fn count_attrs(v $T) int {
	n := 0
	$for f in $typeof(T).fields {
		n += f.attributes.len
	}
	return n
}

hidden_at_comptime :: $run count_hidden()

fn test_field_attributes_read_in_loop() {
	n := 0
	for _ in 0..10 {
		$for f in $typeof(Row).fields {
			for attr in f.attributes {
				if attr == 'hidden' {
					n++
				}
			}
		}
	}
	assert n == 20
}

fn test_field_attributes_values() {
	names := []string{}
	$for f in $typeof(Row).fields {
		if f.name == 'a' {
			assert f.attributes.len == 2
			assert f.attributes[0] == 'hidden'
			assert f.attributes[1] == 'short: x'
		}
		if f.name == 'b' {
			assert f.attributes.len == 0
		}
		names << f.name
	}
	assert names.len == 3
	names.free()
}

fn test_field_attributes_passed_to_fn() {
	assert count_hidden() == 2
}

fn test_field_attributes_in_poly_fn() {
	assert count_attrs(Row{}) == 3
}

fn test_field_attributes_in_comptime_run() {
	assert hidden_at_comptime == 2
}

fn test_method_attributes() {
	n := 0
	$for m in $typeof(Cmds).methods {
		for attr in m.attributes {
			if attr == 'cmd' {
				n++
			}
		}
	}
	assert n == 1
}
