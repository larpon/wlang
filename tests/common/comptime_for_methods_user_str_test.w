$import mem

struct Gadget {
	n int
}

fn (g &Gadget) str(a mem.Allocator) string {
	return 'gadget ${g.n}'@(a)
}

fn (g &Gadget) twice() int {
	return g.n * 2
}

struct Widget {
	n int
}

fn (w &Widget) twice() int {
	return w.n * 2
}

fn method_names(v &$T) string {
	s := ''
	$for m in $typeof(T).methods {
		s = '${s} ${m.name}'@temp
	}
	return s
}

fn test_user_str_method_is_listed() {
	g := Gadget{n: 1}
	assert '${g}' == 'gadget 1'
	assert method_names(&g) == ' str twice'
}

fn test_generated_str_method_is_not_listed() {
	w := Widget{n: 1}
	assert '${w}'.len > 0
	assert method_names(&w) == ' twice'
}
