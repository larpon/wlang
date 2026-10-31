$import mem

struct Pt {
	x int
	y int
}

enum Color {
	red
	green
}

struct Person {
	name string
	at   Pt
}

struct Custom {
	n int
}

fn (c Custom) str(a mem.Allocator) string {
	return 'Custom<${c.n}>'@(a)
}

fn label() string {
	p := Pt{x: 3, y: 4}
	return 'p is ${p}'
}

fn nested() string {
	n := Person{name: 'a', at: Pt{x: 1, y: 2}}
	return '${n.at.x} in ${n}'
}

fn enum_label() string {
	c := Color.green
	return 'c is ${c}'
}

fn custom_label() string {
	c := Custom{n: 5}
	return 'c is ${c}'
}

l :: $run label()
nl :: $run nested()
el :: $run enum_label()
cl :: $run custom_label()

fn test_comptime_run_string_interpolate_struct() {
	assert l == 'p is Pt {\n  x: 3\n  y: 4\n}'
	assert nl.len > 0
	assert el == 'c is .green'
	assert cl == 'c is Custom<5>'

	p := Pt{x: 3, y: 4}
	assert 'p is ${p}'@temp == l
	c := Custom{n: 5}
	assert 'c is ${c}'@temp == cl
	println(l)
	println(el)
	println(cl)
}
