$import os
$import encoding.json

enum JobTitle {
	worker
	executive
	manager = 5
}

struct Address {
	street string
	city   string
}

struct Pet {
	name           string @[json: 'Name']
	nicknames      []string
	age            u64
	income         int
	height         f32
	weight         f64
	has_furr       bool
	title          JobTitle
	address        Address
	meal_frequency #[string]int
	position       [2]i16
	extra          json.Any
	note           string @[omitempty]
	secret         int @[skip]
}

struct Required {
	id   int @[required]
	name string
}

struct Point {
	x int
	y int
}

fn (p &Point) to_json() string {
	return '"${p.x},${p.y}"'@temp
}

fn (p &Point) from_json(any json.Any) {
	text := any.string(context.temp_allocator)
	p.x = text.all_before(',', context.temp_allocator).int()
	p.y = text.all_after(',', context.temp_allocator).int()
}

struct Shape {
	points []Point
}

fn make_pet() Pet {
	return Pet{
		name:           'Mr. Scratchy "McEvilPaws"'
		nicknames:      ['Freddy', 'Fred', 'Charles']
		age:            8
		income:         -1
		height:         0.8
		weight:         12.25
		has_furr:       true
		title:          .manager
		address:        Address{
			street: '1428 Elm Street'
			city:   'Springwood'
		}
		meal_frequency: #{
			'bones': 2
		}
		position:       [i16(-3), 4]
		secret:         42
	}
}

fn test_encode() {
	assert json.encode(make_pet()) == '{"Name":"Mr. Scratchy \\"McEvilPaws\\"","nicknames":["Freddy","Fred","Charles"],"age":8,"income":-1,"height":0.8,"weight":12.25,"has_furr":true,"title":"manager","address":{"street":"1428 Elm Street","city":"Springwood"},"meal_frequency":{"bones":2},"position":[-3,4],"extra":null}'
}

fn test_encode_pretty() {
	assert json.encode_pretty(Address{street: 'Elm', city: 'X'}) == '{\n  "street": "Elm",\n  "city": "X"\n}'
	assert json.encode_pretty([[1, 2], []int{}]) == '[\n  [\n    1,\n    2\n  ],\n  []\n]'
	assert json.encode_pretty(#[string]int{}) == '{}'
}

fn test_decode() {
	pet := make_pet()
	decoded := json.decode.<Pet>(json.encode(pet)) or { panic(err.msg()) }
	assert decoded.name == pet.name
	assert decoded.nicknames == pet.nicknames
	assert decoded.age == pet.age
	assert decoded.income == pet.income
	assert decoded.height == pet.height
	assert decoded.weight == pet.weight
	assert decoded.has_furr
	assert decoded.title == .manager
	assert decoded.address == pet.address
	assert decoded.meal_frequency['bones'] == 2
	assert decoded.position[0] == -3 && decoded.position[1] == 4
	assert decoded.extra.kind == .null
	assert decoded.secret == 0
}

fn test_decode_values() {
	assert json.decode.<int>(' 42 ') or { 0 } == 42
	assert json.decode.<i8>('-128') or { 0 } == -128
	assert json.decode.<u64>('18446744073709551615') or { 0 } == u64(18446744073709551615)
	assert json.decode.<i64>('-9223372036854775808') or { 0 } == i64(-9223372036854775807) - 1
	assert json.decode.<int>('1e3') or { 0 } == 1000
	assert json.decode.<f64>('-1.5e-3') or { 0 } == -0.0015
	assert json.decode.<bool>('false') or { true } == false
	assert json.decode.<string>('"a\\tb\\u00e9\\ud83d\\ude00\\/"') or { '' } == 'a\tbé😀/'
	assert json.decode.<[]f64>('[1, 2.5]') or { []f64{} } == [1.0, 2.5]
	assert json.decode.<JobTitle>('"executive"') or { .worker } == .executive
	assert json.decode.<JobTitle>('5') or { .worker } == .manager
	assert json.decode.<rune>('"é"') or { `x` } == `é`
	assert json.decode.<[]rune>('["a", "😀"]') or { []rune{} } == [`a`, `😀`]
	m := json.decode.<#[int]string>('{"1": "a", "-2": "b"}') or { panic(err.msg()) }
	assert m[1] == 'a' && m[-2] == 'b'
	assert json.decode.<Address>('{"street": null, "unknown": [{"a": [1, {}]}], "city": "X"}') or {
		panic(err.msg())
	} == Address{
		city: 'X'
	}
	assert json.decode.<[]int>('\xEF\xBB\xBF[]') or { [1] } == []int{}
}

fn test_decode_errors() {
	cases := #{
		'': 'unexpected end of text at line 1, column 1'
		'[1,]': 'expected value at line 1, column 4'
		'[1 2]': 'expected `,` or `]` at line 1, column 4'
		'{"a" 1}': 'expected `:` at line 1, column 6'
		'{"a": 1,}': 'expected string key at line 1, column 9'
		'{\n  "a": 01\n}': 'expected `,` or `}` at line 2, column 9'
		'[1] [2]': 'unexpected data after value at line 1, column 5'
		'"abc': 'unterminated string at line 1, column 1'
		'"a\\x"': 'invalid escape sequence at line 1, column 3'
		'"\\ud800"': 'lone UTF-16 surrogate at line 1, column 2'
		'"\\ud800\\u0041"': 'invalid UTF-16 surrogate pair at line 1, column 2'
		'"\\u12g4"': 'invalid `\\u` escape at line 1, column 6'
		'"a\tb"': 'control character in string at line 1, column 3'
		'"\xC0\x80"': 'invalid UTF-8 in string at line 1, column 2'
		'-': 'unexpected end of text at line 1, column 2'
		'1.': 'invalid number at line 1, column 1'
		'.5': 'expected value at line 1, column 1'
		'+1': 'expected value at line 1, column 1'
		'tru': 'unexpected end of text at line 1, column 4'
		'nul1': 'invalid literal at line 1, column 1'
		'${'['.repeat(101)}${']'.repeat(101)}': 'nesting too deep at line 1, column 101'
	}
	for text, msg in cases {
		json.validate(text) or {
			assert err.msg() == 'json: ${msg}', text
			continue
		}
		assert false, 'accepted invalid JSON `${text}`'
	}
	for text, msg in cases {
		json.parse(text) or {
			assert err.msg() == 'json: ${msg}', text
			continue
		}
		assert false, 'parsed invalid JSON `${text}`'
	}
	json.decode.<u8>('256') or {
		assert err.msg() == 'json: number out of range at line 1, column 1'
	}
	json.decode.<u32>('-1') or {
		assert err.msg() == 'json: number out of range at line 1, column 1'
	}
	json.decode.<int>('1.5') or {
		assert err.msg() == 'json: number is not an integer at line 1, column 1'
	}
	json.decode.<int>('"1"') or {
		assert err.msg() == 'json: expected number at line 1, column 1'
	}
	json.decode.<[2]int>('[1, 2, 3]') or {
		assert err.msg() == 'json: too many array elements at line 1, column 8'
	}
	json.decode.<JobTitle>('"boss"') or {
		assert err.msg() == 'json: unknown enum value at line 1, column 1'
	}
	json.decode.<Required>('{"name": "x"}') or {
		assert err.msg() == 'json: missing required field `id`'
	}
	required := json.decode.<Required>('{"id": 0}') or { panic(err.msg()) }
	assert required.id == 0
}

fn test_custom_methods() {
	shape := Shape{
		points: [Point{x: 1, y: 2}, Point{x: -3, y: 4}]
	}
	text := json.encode(shape)
	assert text == '{"points":["1,2","-3,4"]}'
	decoded := json.decode.<Shape>(text) or { panic(err.msg()) }
	assert decoded.points == shape.points
}

fn test_encode_values() {
	assert json.encode('\x00\x1f\x08\f\n\r\t"\\/<é😀') == '"\\u0000\\u001f\\b\\f\\n\\r\\t\\"\\\\/<é😀"'
	assert json.encode('a\xFFb\xC3') == '"a\\ufffdb\\ufffd"'
	assert json.encode([0.1, 1.0, -0.0, 1e300, 1.5e-10, 3.0e15]) == '[0.1,1,-0.0,1e+300,1.5e-10,3000000000000000]'
	nan := 0.0
	nan = nan / nan
	inf := 1e308 * 10.0
	assert json.encode([nan, inf, -inf]) == '[null,null,null]'
	assert json.encode([u64(18446744073709551615)]) == '[18446744073709551615]'
	assert json.encode([i64(-9223372036854775807) - 1]) == '[-9223372036854775808]'
	assert json.encode(#{1: true}) == '{"1":true}'
	assert json.encode([`a`, `é`, `😀`]) == '["a","é","😀"]'
	ptr := &Address{
		city: 'X'
	}
	nil_ptr := &Address(nil)
	assert json.encode([ptr, nil_ptr]) == '[{"street":"","city":"X"},null]'
}

fn test_any() {
	text := '{"a": {"b": [1, 2, {"c": "x"}]}, "d.e": true, "big": 123456789012345678901234567890, "f": -2.5, "s": "7", "n": null}'
	doc := json.parse(text) or { panic(err.msg()) }
	assert doc.root.kind == .map
	assert doc.value('a.b[2].c').string() == 'x'
	assert doc.value('a.b').array().len == 3
	assert doc.value('a.b[1]').int() == 2
	assert doc.value('a.b.[0]').i64() == 1
	assert doc.value('"d.e"').bool()
	assert doc.value("'d.e'").bool()
	assert doc.value('big').string() == '123456789012345678901234567890'
	assert doc.value('big').f64() == 1.2345678901234568e+29
	assert doc.value('f').f64() == -2.5
	assert doc.value('f').int() == -2
	assert doc.value('s').int() == 7
	assert doc.value('n').kind == .null
	assert doc.value('a.b[3]').kind == .null
	assert doc.value('a.x').kind == .null
	assert doc.value('a.b[x]').kind == .null
	assert doc.value('a.b.c').kind == .null
	assert doc.value('missing').default_to(json.to_any(5)).int() == 5
	doc.value_opt('a.missing') or {
		assert err.msg() == 'json: no value for key `a.missing`'
	}
	a_map := doc.value('a').as_map()
	assert a_map.value('b[2].c').text() == 'x'
	assert a_map.value('b.c').kind == .null
	assert a_map.value('[0]').kind == .null
	a_map.free()
	assert doc.value('a.b').array().value('[2].c').text() == 'x'
	assert doc.value('a.b').as_map().len == 0
	assert doc.value('a').array().len == 0
	assert doc.value('a').members().len == 1
	assert doc.value('a').members()[0].key == 'b'
	assert doc.value('a.b').members().len == 0
	assert doc.value('a.b[0]').text() == '1'
	assert doc.value('s').text() == '7'
	assert doc.value('"d.e"').text() == ''
	assert doc.value('a.b').text() == ''
	assert doc.value('a.b').array().as_strings() == ['1', '2', '{"c":"x"}']
	assert doc.value('a.b[2]').as_map().as_strings()['c'] == 'x'
	assert doc.to_json() == '{"a":{"b":[1,2,{"c":"x"}]},"d.e":true,"big":123456789012345678901234567890,"f":-2.5,"s":"7","n":null}'
	assert json.encode(doc.root) == doc.to_json()
	doc.free()
}

fn test_any_decode() {
	doc := json.parse('{"street": "Elm", "city": "X", "other": 1}') or { panic(err.msg()) }
	defaults := Address{
		street: 'Main'
		city:   'Y'
	}
	assert doc.reflect(defaults) == Address{
		street: 'Elm'
		city:   'X'
	}
	partial := json.parse('{"city": "Z"}') or { panic(err.msg()) }
	assert partial.decode(defaults) or { panic(err.msg()) } == Address{
		street: 'Main'
		city:   'Z'
	}
	pet_any := json.to_any(make_pet())
	assert pet_any.value('address.city').string() == 'Springwood'
	assert pet_any.value('title').string() == 'manager'
	assert pet_any.reflect(Pet{}).nicknames == make_pet().nicknames
}

fn test_free() {
	value := json.decode.<json.Any>('{"a": ["x", 1.5, {"": ""}], "b": null}') or { panic(err.msg()) }
	assert value.to_json() == '{"a":["x",1.5,{"":""}],"b":null}'
	value.free()
	doc := json.parse('"text"') or { panic(err.msg()) }
	assert doc.root.text() == 'text'
	doc.free()
}

fn test_parse_file() {
	path := os.join_path(os.w_tmp_dir(), 'json_parse_file_test_${os.getpid()}.json')
	os.write_file(path, '{"a": [true]}') or { panic(err.msg()) }
	doc := json.parse_file(path) or { panic(err.msg()) }
	os.rm(path) or {}
	assert doc.value('a[0]').bool()
	doc.free()
	json.parse_file(path) or { return }
	assert false
}
