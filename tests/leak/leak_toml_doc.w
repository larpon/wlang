$import encoding.toml

c_toml_text :: '
title = "a \\"quoted\\" \\u00e9 string"
a.b.c = 1
"q.k" = \'literal\'
dob = 1979-05-27T07:32:00.5-08:00

[[fruit]]
name = "apple"
tags = ["x", "y\\n"]

[[fruit]]
name = "banana"
inline = { k = "v" }
'

fn main() {
	acc := 0
	i := 0
	for i < 100 {
		temp_doc := toml.parse_text(c_toml_text, context.temp_allocator) or { panic(err.msg()) }
		acc = acc + temp_doc.value('fruit').array().len
		title := temp_doc.value_opt('title') or { toml.null }
		acc = acc + int(title.text().len)
		context.temp_allocator.reset()

		doc := toml.parse_text(c_toml_text, context.@allocator) or { panic(err.msg()) }
		acc = acc + int(doc.value('fruit[1].inline.k').text().len)
		acc = acc + doc.value('a.b.c').int()
		doc.free()
		i = i + 1
	}
	assert acc > 0
	println('ok')
}
