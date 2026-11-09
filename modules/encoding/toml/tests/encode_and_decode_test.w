$import encoding.toml

enum JobTitle {
	worker
	executive
	manager
}

struct Pet {
	name           string
	nicknames      []string
	age            u64
	income         int
	height         f32
	has_furr       bool
	title          JobTitle
	address        Address
	meal_frequency #[string]int
}

struct Address {
	street string
	city   string
}

struct AnyStruct {
	val toml.Any
}

struct Employee {
	name     string
	age      int
	salary   f32
	is_human bool
	title    JobTitle
}

struct Arrs {
	strs  []string
	bools []bool
	ints  []int
	i64s  []i64
	u64s  []u64
	f32s  []f32
	f64s  []f64
	dts   []toml.DateTime
	dates []toml.Date
	times []toml.Time
}

struct AnyArr {
	arr []toml.Any
}

fn test_encode_and_decode() {
	p := Pet{
		name:           'Mr. Scratchy McEvilPaws'
		nicknames:      ['Freddy', 'Fred', 'Charles']
		age:            8
		income:         -1
		height:         0.8
		has_furr:       true
		title:          .manager
		address:        Address{
			street: '1428 Elm Street'
			city:   'Springwood'
		}
		meal_frequency: #{
			'bones': 2
			'kibble': 5
		}
	}
	s := 'name = "Mr. Scratchy McEvilPaws"
nicknames = [
  "Freddy",
  "Fred",
  "Charles"
]
age = 8
income = -1
height = 0.8
has_furr = true
title = 2
address = { street = "1428 Elm Street", city = "Springwood" }
meal_frequency = { bones = 2, kibble = 5 }'
	assert toml.encode(p) == s
	assert toml.decode.<Pet>(s) or { panic(err.msg()) } == p
}

fn test_encode_and_decode_any() {
	a := AnyStruct{
		val: toml.to_any(10)
	}
	s := 'val = 10'
	assert toml.encode(a) == s
	decoded := toml.decode.<AnyStruct>(s) or { panic(err.msg()) }
	assert decoded.val.int() == 10
}

pub fn (e &Employee) to_toml() string {
	mp := #[string]toml.Any{}
	mp['name'] = toml.to_any(e.name)
	mp['age'] = toml.to_any(e.age)
	mp['is_human'] = toml.to_any(e.is_human)
	// change some values to assert that the custom method is used instead of generic encoding
	mp['salary'] = toml.to_any(e.salary + f32(5000.0))
	mp['title'] = toml.to_any(int(e.title) + 1)
	return mp.to_toml()
}

pub fn (e &Employee) from_toml(any toml.Any) {
	mp := any.as_map()
	e.name = mp['name'].string()
	e.age = mp['age'].int()
	e.is_human = mp['is_human'].bool()
	// change some values to assert that the custom method is used instead of generic decoding
	e.salary = mp['salary'].f32() - f32(15000.0)
	e.title = JobTitle(mp['title'].int() - 2)
}

fn test_custom_encode_and_decode() {
	x := Employee{
		name:     'Peter'
		age:      28
		salary:   95000.5
		is_human: true
		title:    .executive
	}
	s := toml.encode(x)
	assert s == 'name = "Peter"
age = 28
is_human = true
salary = 100000.5
title = 2'
	y := toml.decode.<Employee>(s) or { panic(err.msg()) }
	assert y.name == 'Peter'
	assert y.age == 28
	assert y.salary == f32(85000.5)
	assert y.is_human == true
	assert y.title == .worker
}

struct Example1 {
	arr []Problem
}

struct Example2 {
	arr []Problem
}

struct Problem {
	x int
}

pub fn (example &Example1) to_toml() string {
	return '[This is Valid]'
}

pub fn (problem &Problem) to_toml() string {
	return 'a problem'
}

fn test_custom_encode_of_complex_struct() {
	assert toml.encode(Example1{}) == '[This is Valid]'
	assert toml.encode(Example2{arr: [Problem{}, Problem{}]}) == 'arr = [
  "a problem",
  "a problem"
]'
}

struct Example3 {
	arr_arr [][]Problem
}

struct Example4 {
	mp #[string]Problem
}

pub fn (example &Example3) to_toml() string {
	return '[This is Valid]'
}

pub fn (example &Example4) to_toml() string {
	return '[This is Valid]'
}

fn test_custom_encode_of_nested_complex_struct() {
	assert toml.encode(Example3{}) == '[This is Valid]'
	assert toml.encode(Example4{}) == '[This is Valid]'
}

struct Example5 {
	mp #[string]Problem
}

fn test_map_encode_of_complex_struct() {
	mp := #[string]Problem{}
	mp['key_one'] = Problem{}
	mp['key_two'] = Problem{}
	assert toml.encode(Example5{mp: mp}) == 'mp = { key_one = "a problem", key_two = "a problem" }'
}

struct Example6 {
	ptr &void
	r   rune
}

fn test_encode_for_exotic_types() {
	assert toml.encode(Example6{ptr: nil, r: `🚀`}) == 'ptr = "0x0"\nr = "🚀"'
}

fn test_array_encode_decode() {
	a := Arrs{
		strs:  ['foo', 'bar']
		bools: [true, false]
		ints:  [-1, 2]
		i64s:  [i64(-2)]
		u64s:  [u64(123)]
		f32s:  [f32(1.0), 2.5]
		f64s:  [100000.5, -123.0]
		dts:   [toml.DateTime{datetime: '1979-05-27T07:32:00Z'}, toml.DateTime{datetime: '1979-05-27T07:32:00Z'}]
		dates: [toml.Date{date: '1979-05-27'}, toml.Date{date: '2022-12-31'}]
		times: [toml.Time{time: '07:32:59'}, toml.Time{time: '17:32:04'}]
	}
	s := 'strs = [
  "foo",
  "bar"
]
bools = [
  true,
  false
]
ints = [
  -1,
  2
]
i64s = [
  -2
]
u64s = [
  123
]
f32s = [
  1.0,
  2.5
]
f64s = [
  100000.5,
  -123.0
]
dts = [
  1979-05-27T07:32:00Z,
  1979-05-27T07:32:00Z
]
dates = [
  1979-05-27,
  2022-12-31
]
times = [
  07:32:59,
  17:32:04
]'
	assert toml.encode(a) == s
	assert toml.decode.<Arrs>(s) or { panic(err.msg()) } == a
	any_a := AnyArr{
		arr: [toml.to_any(10), toml.to_any(20), toml.to_any(30)]
	}
	any_s := 'arr = [
  10,
  20,
  30
]'
	assert toml.encode(any_a) == any_s
	decoded := toml.decode.<AnyArr>(any_s) or { panic(err.msg()) }
	ints := []int{}
	for item in decoded.arr {
		ints << item.int()
	}
	assert ints == [10, 20, 30]
}

fn test_decode_doc() {
	doc := toml.parse_text('name = "Peter"
age = 28
is_human = true
salary = 100000.5
title = 2') or { panic(err.msg()) }
	e := doc.decode(Employee{}) or { panic(err.msg()) }
	assert e.name == 'Peter'
	assert e.age == 28
	assert e.salary == f32(100000.5)
	assert e.is_human == true
	assert e.title == .manager
}

fn test_unsupported_type() {
	s := 'name = "Peter"'
	err_msg := 'toml.decode: expected struct, found '
	toml.decode.<string>(s) or {
		assert err.msg() == '${err_msg}string'
	}
	toml.decode.<[]string>(s) or {
		assert err.msg() == '${err_msg}[]string'
	}
	toml.decode.<int>(s) or {
		assert err.msg() == '${err_msg}int'
	}
	toml.decode.<[]f32>(s) or {
		assert err.msg() == '${err_msg}[]f32'
	}
	doc := toml.parse_text(s) or { panic(err.msg()) }
	assert doc.value('name').string() == 'Peter'
	doc.decode('') or {
		assert err.msg() == 'Doc.decode: expected struct, found string'
	}
}

fn test_date_array_decode_with_spaces() {
	s := '
dates = [ 1979-05-27    , 2022-12-31    ]
'
	a := Arrs{
		dates: [toml.Date{date: '1979-05-27'}, toml.Date{date: '2022-12-31'}]
	}
	assert toml.decode.<Arrs>(s) or { panic(err.msg()) } == a
}
