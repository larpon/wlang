$import './test_modules/samenamecfg' as samenamecfg

struct Cfg {
	inner samenamecfg.Cfg // <- this is not a recursion...
	name  string
}

fn main() {
	c := Cfg{
		inner: samenamecfg.Cfg{
			n: 3
		}
		name:  'outer'
	}
	assert c.inner.n == 3
	println('${c.name} ${c.inner.n}')
}
