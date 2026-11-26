$import mem.leak
$import encoding.json

c_json_text :: '{"title": "a \\"quoted\\" \\u00e9 string", "n": 12, "f": 2.5, "ok": true, "none": null,
"tags": ["x", "y\\n", [1, 2]], "owner": {"name": "Tom", "dob": "1979-05-27"}, "e": {}, "a": []}'

struct Owner {
	name string
	tags []string
}

fn test_parse_frees_all_memory() {
	la := leak.make_allocator()
	doc := json.parse(c_json_text, la.allocator()) or { panic(err.msg()) }
	assert doc.value('owner.name').text() == 'Tom'
	assert la.allocs > 0
	doc.free()
	assert la.ok(), la.summary(context.temp_allocator)
}

// read_views reads views and values of `doc` with all accessors.
fn read_views(doc &json.Doc) {
	root := doc.to_any()
	tags := doc.value('tags')
	assert tags.array().len == 3
	assert tags.members().len == 0
	assert tags.text() == ''
	assert tags.value('[2].[1]').int() == 2
	assert tags.array().value('[1]').text() == 'y\n'
	owner := doc.value_opt('owner') or { panic(err.msg()) }
	assert owner.members().len == 2
	assert owner.members()[1].key == 'dob'
	assert owner.array().len == 0
	name := owner.get('name') or { json.null }
	assert name.text() == 'Tom'
	assert root.value('title').text() == 'a "quoted" é string'
	assert doc.value('n').text() == '12'
	assert doc.value('n').i64() == 12
	assert doc.value('n').u64() == 12
	assert doc.value('f').f32() == 2.5
	assert doc.value('ok').bool()
	assert doc.value('none').kind == .null
	assert doc.value('e').members().len == 0
	assert doc.value('a').array().len == 0
	assert doc.value('missing').default_to(owner).kind == .map
	assert doc.value('owner.name.x').kind == .null
	assert doc.value('tags[x]').kind == .null
}

fn test_accessors_allocate_nothing() {
	doc := json.parse(c_json_text) or { panic(err.msg()) }
	la := leak.make_allocator()
	push_context {
		context.@allocator = la.allocator()
		context.temp_allocator = la.allocator()
		read_views(&doc)
	}
	assert la.allocs == 0, la.summary(context.temp_allocator)
	doc.free()
}

fn test_conversions_are_freed() {
	doc := json.parse(c_json_text) or { panic(err.msg()) }
	la := leak.make_allocator()
	a := la.allocator()
	text := doc.value('n').string(a)
	assert text == '12'
	a.free(text.str)
	owner_json := doc.value('owner').to_json(a)
	assert owner_json == '{"name":"Tom","dob":"1979-05-27"}'
	a.free(owner_json.str)
	strs := doc.value('tags').array().as_strings(a)
	assert strs[2] == '[1,2]'
	for s in strs {
		a.free(s.str)
	}
	strs.free()
	owner := doc.value('owner').as_map(a)
	assert owner['name'].text() == 'Tom'
	assert owner.value('dob').text() == '1979-05-27'
	map_strs := owner.as_strings(a)
	assert map_strs['dob'] == '1979-05-27'
	for k, v in map_strs {
		a.free(k.str)
		a.free(v.str)
	}
	map_strs.free()
	// the keys and values of the map are views of the document
	owner.free()
	assert doc.value('tags').as_map(a).len == 0
	doc_text := doc.to_json(a)
	a.free(doc_text.str)
	assert la.ok(), la.summary(context.temp_allocator)
	doc.free()
}

fn test_clone_decode_and_to_any_are_freed() {
	doc := json.parse(c_json_text) or { panic(err.msg()) }
	la := leak.make_allocator()
	a := la.allocator()
	owner := doc.value('owner').clone(a)
	assert owner.value('name').text() == 'Tom'
	doc.free()
	assert owner.value('dob').text() == '1979-05-27'
	owner.free(a)
	assert owner.kind == .null
	value := json.decode.<json.Any>(c_json_text, a) or { panic(err.msg()) }
	assert value.value('tags[1]').text() == 'y\n'
	value.free(a)
	owner_any := json.to_any(Owner{
		name: 'Tom'
		tags: ['x', 'y']
	}, a)
	decoded := owner_any.decode(Owner{}, a) or { panic(err.msg()) }
	assert decoded.tags == ['x', 'y']
	reflected := owner_any.reflect(Owner{}, a)
	assert reflected.name == 'Tom'
	for item in [decoded, reflected] {
		a.free(item.name.str)
		for tag in item.tags {
			a.free(tag.str)
		}
		item.tags.free()
	}
	owner_any.free(a)
	assert la.ok(), la.summary(context.temp_allocator)
}

struct Point {
	x int
	y int
}

fn (p &Point) to_json() string {
	return '"${p.x},${p.y}"'
}

fn (p &Point) from_json(any json.Any) {
	p.x = any.text().all_before(',', context.temp_allocator).int()
	p.y = any.text().all_after(',', context.temp_allocator).int()
}

fn test_custom_methods_free_their_memory() {
	la := leak.make_allocator()
	a := la.allocator()
	points := [
		Point{x: 1, y: 2},
		Point{x: 3, y: 4},
	]
	text := json.encode(points, a)
	assert text == '["1,2","3,4"]'
	decoded := json.decode.<[]Point>(text, a) or { panic(err.msg()) }
	assert decoded == points
	decoded.free()
	a.free(text.str)
	assert la.ok(), la.summary(context.temp_allocator)
}
