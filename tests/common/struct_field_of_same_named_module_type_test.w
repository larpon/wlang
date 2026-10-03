$import './test_modules/samenamecfg' as samenamecfg

struct Cfg {
	inner samenamecfg.Cfg // <- this is not a recursion...
	name  string
}

fn test_struct_field_of_same_named_module_type() {
	c := Cfg{
		inner: samenamecfg.Cfg{
			n: 3
		}
		name:  'outer'
	}
	assert c.inner.n == 3
	println('${c.name} ${c.inner.n}')
}
