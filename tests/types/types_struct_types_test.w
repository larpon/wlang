struct St {}

struct St1f {
	f1 int
}

struct St2f {
	f1 int
	f2 f64
}

struct St1m {}

fn (s &St1m) m1() {}

struct St1m1r {}

fn (s &St1m1r) m1r() int {
	return 0
}

struct St2m {}

fn (s &St2m) m1() {}

fn (s &St2m) m2() {}

struct St1f1m {
	f1 f64
}

fn (s &St1f1m) m1() {}

fn test_struct_types() {
	a1 :: St{}
	assert $typeof(a1).name == 'St'
	assert $typeof(a1).kind == .struct
	a2 :: St1f{}
	assert $typeof(a2).name == 'St1f'
	a3 :: St2f{}
	assert $typeof(a3).name == 'St2f'
	assert $typeof(St2f).size == 16
	a4 :: St1m{}
	a4.m1()
	assert $typeof(a4).name == 'St1m'
	a5 :: St1m1r{}
	assert a5.m1r() == 0
	assert $typeof(a5).name == 'St1m1r'
	a6 :: St2m{}
	a6.m1()
	a6.m2()
	assert $typeof(a6).name == 'St2m'
	a7 :: St1f1m{}
	a7.m1()
	assert $typeof(a7).name == 'St1f1m'
}

fn test_struct_fields() {
	count := 0
	$for f in $typeof(St2f).fields {
		if count == 0 {
			assert f.name == 'f1'
			assert f.type.name == 'int'
		} else {
			assert f.name == 'f2'
			assert f.type.name == 'f64'
		}
		count += 1
	}
	assert count == 2
	$for f in $typeof(St1f1m).fields {
		assert f.name == 'f1'
		assert f.type.name == 'f64'
	}
}

fn test_struct_methods() {
	count := 0
	$for m in $typeof(St2m).methods {
		count += 1
	}
	assert count == 2
	$for m in $typeof(St1m1r).methods {
		assert m.name == 'm1r'
		assert m.return_type.name == 'int'
	}
}
