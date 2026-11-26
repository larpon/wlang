$import encoding.toml

c_toml_text :: '
title = "a \\"quoted\\" string"
dates = [1979-05-27]

[owner]
name = "Tom"
tags = ["x", "y"]

[[fruit]]
name = "apple"
'

struct Owner {
	name string
	tags []string
}

fn main() {
	acc := 0
	for _ in 0..10 {
		doc := toml.parse_text(c_toml_text) or { panic(err.msg()) }
		// accessors return views of the document
		owner := doc.value('owner')
		acc += owner.as_map().len + doc.value('fruit').array().len + doc.value('title').as_map().len
		acc += int(owner.value('tags[1]').text().len) + int(doc.value('dates[0]').date().date.len)
		acc += doc.value('owner.tags').as_map().len + owner.as_map().value('tags').array().len
		// conversions return new memory
		name := owner.value('name').string()
		acc += int(name.len)
		context.@allocator.free(name.str)
		owner_toml := owner.to_toml()
		acc += int(owner_toml.len)
		context.@allocator.free(owner_toml.str)
		tags := owner.value('tags').array().as_strings()
		for tag in tags {
			context.@allocator.free(tag.str)
		}
		tags.free()
		strs := doc.value('fruit[0]').as_map().as_strings()
		for k, v in strs {
			context.@allocator.free(k.str)
			context.@allocator.free(v.str)
		}
		strs.free()
		owner_struct := owner.reflect(Owner{})
		value := toml.to_any(owner_struct)
		acc += value.as_map().len
		value.free()
		context.@allocator.free(owner_struct.name.str)
		for tag in owner_struct.tags {
			context.@allocator.free(tag.str)
		}
		owner_struct.tags.free()
		copy := owner.clone()
		doc.free()
		acc += copy.value('tags').array().len
		copy.free()
	}
	assert acc > 0
	println('ok')
}
