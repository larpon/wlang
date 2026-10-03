$import './test_modules/strmapmod' as strmapmod

fn main() {
	t := strmapmod.make()
	s := t.str()
	assert s == "Table {\n  name: 'a'\n  pos: #{'x': 1}\n}"
	println(s)
}
