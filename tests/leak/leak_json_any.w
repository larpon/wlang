$import encoding.json

c_json_text :: '{"title": "a \\"quoted\\" string", "owner": {"name": "Tom", "tags": ["x", "y"]}, "fruit": [{"name": "apple"}]}'

struct Owner {
	name string
	tags []string
}

fn main() {
	acc := 0
	for _ in 0..10 {
		doc := json.parse(c_json_text) or { panic(err.msg()) }
		// accessors return views of the document
		owner := doc.value('owner')
		acc += owner.members().len + doc.value('fruit').array().len + doc.value('title').members().len
		acc += int(owner.value('tags[1]').text().len) + owner.value('tags').array().len
		// conversions return new memory
		name := owner.value('name').string()
		acc += int(name.len)
		context.@allocator.free(name.str)
		owner_json := owner.to_json()
		acc += int(owner_json.len)
		context.@allocator.free(owner_json.str)
		tags := owner.value('tags').array().as_strings()
		for tag in tags {
			context.@allocator.free(tag.str)
		}
		tags.free()
		owner_map := owner.as_map()
		acc += owner_map.value('tags').array().len
		fruit_map := doc.value('fruit[0]').as_map()
		strs := fruit_map.as_strings()
		fruit_map.free()
		for k, v in strs {
			context.@allocator.free(k.str)
			context.@allocator.free(v.str)
		}
		strs.free()
		owner_map.free()
		owner_struct := owner.reflect(Owner{})
		value := json.to_any(owner_struct)
		acc += value.members().len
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
