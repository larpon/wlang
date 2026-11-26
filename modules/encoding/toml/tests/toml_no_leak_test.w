$import mem
$import mem.leak
$import encoding.toml

c_testdata_dir :: '${@w.modules}/encoding/toml/tests/testdata'

c_toml_text :: '
title = "a \\"quoted\\" \\u00e9 string"
multi = """
two\\tlines \\
  joined"""
literal = \'C:\\path\'
a.b.c = 1
a.b."d.e" = true
"quoted key" = 3.5
dates = [1979-05-27]
times = [07:32:00, 1979-05-27T07:32:00.5-08:00]

[[fruit]]
name = "apple"
tags = ["x", "y\\n", [1, 2]]

[[fruit]]
name = "banana"
inline = { k = "v", n = { m = 0x10 } }

[[fruit.variety]]
name = "plantain"

[owner]
dob = 1979-05-27T07:32:00Z
'

struct Config {
	title  string
	multi  string
	owner  toml.Any
	fruit  []toml.Any
	dates  []toml.Date
	values #[string]i64
}

fn count_allocations(user_data &void, mode mem.AllocatorMode, size u64, old_size u64, ptr &void) &void {
	count := &int(user_data)
	*count += 1
	default_allocator := mem.default_allocator()
	return default_allocator.on_alloc(default_allocator.user_data, mode, size, old_size, ptr)
}

fn query_values(doc &toml.Doc) {
	assert doc.value('title').text() == 'a "quoted" é string'
	assert doc.value('a.b.c').int() == 1
	assert doc.value('a.b."d.e"').bool()
	assert doc.value('"quoted key"').f64() == 3.5
	assert doc.value('fruit[1].name').text() == 'banana'
	assert doc.value('fruit[0].tags[1]').text() == 'y\n'
	assert doc.value('fruit[1].inline.n.m').int() == 16
	assert doc.value('fruit[1].variety[0].name').text() == 'plantain'
	assert doc.value('times[1]').text().starts_with('1979-05-27T07:32:00.5')
	assert doc.value('no.such.key').kind == .null
	fruit := doc.value_opt('fruit') or { panic(err.msg()) }
	assert fruit.array_value.len == 2
	owner := doc.value_opt('owner') or { panic(err.msg()) }
	assert owner.kind == .map
	_ := doc.value_opt('no.such.key') or { toml.null }
	assert doc.to_any().kind == .map
}

fn test_parse_text_frees_all_memory() {
	la := leak.make_allocator()
	doc := toml.parse_text(c_toml_text, la.allocator()) or { panic(err.msg()) }
	query_values(&doc)
	assert la.allocs > 0
	doc.free()
	assert la.ok(), la.summary(context.temp_allocator)
	// a second `free` does nothing
	doc.free()
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_parse_file_frees_all_memory() {
	la := leak.make_allocator()
	doc := toml.parse_file('${c_testdata_dir}/toml_test.toml'@temp, la.allocator()) or { panic(err.msg()) }
	assert doc.value('owner.name').text() == 'Tom Preston-Werner'
	doc.free()
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_parse_errors_free_all_memory() {
	la := leak.make_allocator()
	errors := 0
	for text in ['a = "unfinished', '[[x]]\nx = 1\n[x]', 'a = { b = 1, }', 'a = [1,,2]', 'b = "\\q"'] {
		_ := toml.parse_text(text, la.allocator()) or {
			errors++
			toml.Doc{}
		}
	}
	_ := toml.parse_file('/no/such/file.toml', la.allocator()) or {
		errors++
		toml.Doc{}
	}
	assert errors == 6
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_parse_allocates_only_with_the_given_allocator() {
	la := leak.make_allocator()
	context_allocations := 0
	push_context {
		context.@allocator = mem.make_allocator(on_alloc: count_allocations, user_data: &context_allocations)
		doc := toml.parse_text(c_toml_text, la.allocator()) or { panic(err.msg()) }
		query_values(&doc)
		doc.free()
	}
	assert context_allocations == 0
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_decode_frees_the_document() {
	la := leak.make_allocator()
	a := la.allocator()
	cfg := toml.decode.<Config>(c_toml_text, a) or { panic(err.msg()) }
	assert cfg.title == 'a "quoted" é string'
	assert cfg.multi == 'two\tlines joined'
	assert cfg.owner.value('dob').text() == '1979-05-27T07:32:00Z'
	assert cfg.fruit.len == 2
	assert cfg.fruit[1].value('name').text() == 'banana'
	assert cfg.dates.len == 1
	assert cfg.dates[0].date == '1979-05-27'

	a.free(cfg.title.str)
	a.free(cfg.multi.str)
	cfg.owner.free(a)
	for item in cfg.fruit {
		item.free(a)
	}
	cfg.fruit.free()
	for date in cfg.dates {
		a.free(date.date.str)
	}
	cfg.dates.free()
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_any_clone_and_free() {
	la := leak.make_allocator()
	doc := toml.parse_text(c_toml_text, context.temp_allocator) or { panic(err.msg()) }
	fruit := doc.value('fruit').clone(la.allocator())
	assert fruit.value('[0].tags[2].[1]').int() == 2
	fruit.free(la.allocator())
	assert fruit.kind == .null
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_encode_frees_values_in_between() {
	la := leak.make_allocator()
	cfg := Config{
		title:  'encoded'
		dates:  [toml.Date{date: '2001-01-01'}]
		values: #{
			'one': i64(1)
		}
	}
	text := toml.encode(cfg, la.allocator())
	assert text.contains('title = "encoded"')
	la.allocator().free(text.str)
	assert la.ok(), la.summary(context.temp_allocator)
}

fn read_views(doc &toml.Doc) {
	root := doc.to_any()
	fruit := doc.value('fruit')
	assert fruit.array().len == 2
	assert fruit.as_map().len == 0
	assert fruit.text() == ''
	assert fruit.value('[1].name').text() == 'banana'
	assert fruit.array().value('[0].tags[0]').text() == 'x'
	owner := doc.value_opt('owner') or { panic(err.msg()) }
	assert owner.as_map().len == 1
	assert owner.as_map().value('dob').datetime().datetime == '1979-05-27T07:32:00Z'
	assert owner.array().len == 0
	assert root.value('a.b').as_map().value('c').int() == 1
	assert root.value('a.b').as_map().value('"d.e"').bool()
	assert root.as_map().value('no.such').kind == .null
	assert doc.value('dates[0]').date().date == '1979-05-27'
	assert doc.value('times[0]').time().time == '07:32:00'
	assert doc.value('times[0]').text() == '07:32:00'
	assert doc.value('"quoted key"').f32() == 3.5
	assert doc.value('fruit[1].inline.n.m').i64() == 16
	assert doc.value('fruit[1].inline.n.m').u64() == 16
	assert doc.value('no.such').default_to(owner).kind == .map
	assert doc.value('title').default_to(owner).text() == 'a "quoted" é string'
	assert doc.value('a.b.c.x').kind == .null
	assert doc.value('fruit[x]').kind == .null
}

fn test_accessors_allocate_nothing() {
	doc := toml.parse_text(c_toml_text) or { panic(err.msg()) }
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
	doc := toml.parse_text(c_toml_text) or { panic(err.msg()) }
	la := leak.make_allocator()
	a := la.allocator()
	text := doc.value('title').string(a)
	assert text == 'a "quoted" é string'
	a.free(text.str)
	table := doc.value('fruit[1].inline').to_toml(a)
	assert table.contains('k = "v"')
	a.free(table.str)
	strs := doc.value('fruit[0].tags').array().as_strings(a)
	assert strs[1] == 'y\n'
	for s in strs {
		a.free(s.str)
	}
	strs.free()
	map_strs := doc.value('fruit[1].inline').as_map().as_strings(a)
	assert map_strs['k'] == 'v'
	for k, v in map_strs {
		a.free(k.str)
		a.free(v.str)
	}
	map_strs.free()
	assert la.ok(), la.summary(context.temp_allocator)
	doc.free()
}

struct Fruit {
	name string
	tags []string
}

fn test_to_any_and_reflect_are_freed() {
	la := leak.make_allocator()
	a := la.allocator()
	value := toml.to_any(Fruit{
		name: 'apple'
		tags: ['x', 'y']
	}, a)
	assert value.value('tags[1]').text() == 'y'
	fruit := value.reflect(Fruit{}, a)
	assert fruit.name == 'apple'
	assert fruit.tags == ['x', 'y']
	a.free(fruit.name.str)
	for tag in fruit.tags {
		a.free(tag.str)
	}
	fruit.tags.free()
	value.free(a)
	date := toml.to_any(toml.Date{date: '2001-01-01'}, a)
	assert date.date().date == '2001-01-01'
	date.free(a)
	assert la.ok(), la.summary(context.temp_allocator)
}

struct Stamp {
	day int
}

fn (s &Stamp) to_toml() string {
	return 'day ${s.day}'
}

fn test_to_any_of_custom_to_toml_is_freed() {
	la := leak.make_allocator()
	a := la.allocator()
	value := toml.to_any([Stamp{day: 3}], a)
	assert value.value('[0]').text() == 'day 3'
	value.free(a)
	assert la.ok(), la.summary(context.temp_allocator)
}
