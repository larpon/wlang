$import encoding.toml

c_toml_table_text :: 'inline = {a.b = 42}

many.dots.here.dot.dot.dot = {a.b.c = 1, a.b.d = 2}

a = {   a.b  =  1   }
b = {   "a"."b"  =  1   }
c = {   a   .   b  =  1   }
d = {   \'a\'   .   "b"  =  1   }
e = {a.b=1}

[tbl]
a.b.c = {d.e=1}

[tbl.x]
a.b.c = {d.e=1}

[[arr]]
t = {a.b=1}
T = {a.b=1}

[[arr]]
t = {a.b=2}
T = {a.b=2}'

fn test_tables() {
	toml_doc := toml.parse_text(c_toml_table_text) or { panic(err.msg()) }
	assert toml_doc.value('inline.a.b').int() == 42
	assert toml_doc.value('many.dots.here.dot.dot.dot.a.b.c').int() == 1
	assert toml_doc.value('many.dots.here.dot.dot.dot.a.b.d').int() == 2
	assert toml_doc.value('a.a.b').int() == 1
	assert toml_doc.value('b.a.b').int() == 1
	assert toml_doc.value('c.a.b').int() == 1
	assert toml_doc.value('d.a.b').int() == 1
	assert toml_doc.value('e.a.b').int() == 1
	assert toml_doc.value('tbl.a.b.c.d.e').int() == 1
	assert toml_doc.value('tbl.x.a.b.c.d.e').int() == 1
	m := toml_doc.value('tbl').as_map()
	assert m.value('a.b.c.d.e').int() == 1
	assert m.value('x.a.b.c.d.e').int() == 1
	arr := toml_doc.value('arr').array()
	for i in 0..arr.len {
		entry := arr[i].as_map()
		assert entry.value('t.a.b').int() == i + 1
		assert entry.value('T.a.b').int() == i + 1
	}
	arr0 := arr[0].as_map()
	assert arr0.value('t.a.b').int() == 1
	assert arr0.value('T.a.b').int() == 1
	arr1 := arr[1].as_map()
	assert arr1.value('t.a.b').int() == 2
	assert arr1.value('T.a.b').int() == 2
}
