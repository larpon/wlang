$import mem
$import os
$import w.ast.query

enum Mode {
	debug
	release
}

struct Keystore {
	path  string
	alias string
}

struct App {
	name     string
	version  int = 1
	scale    f64
	level    i8
	count    u32
	mode     Mode
	fullscr  bool
	assets   []string
	empty    []string
	stores   []Keystore
	keystore Keystore
	limits   #[string]int
	codes    #[int]Mode
	cache    string @[skip]
}

c_app_text :: "name :: 'Demo' // the name
scale :: 2
level :: -3
count :: 1_000
mode :: .release
fullscr :: true
assets :: ['a', r'b\\\\c']
empty :: []string{}
stores :: [Keystore{path: '/k', alias: 'x'}, Keystore{}]
keystore :: Keystore{
	path: 'release.keystore'
}
limits :: #{'cpu': 2, 'mem': 512, 'a.b[0]': 3}
codes :: #{1: .debug, -2: .release}
"

c_main_text :: "\$import os

version :: '1.2.0'
build :: Build{n: 1, c: c_base + 1}
c_base :: 10

fn main() {
	println(os.args)
}
"

fn test_decode() {
	a := mem.default_allocator()
	app := query.decode.<App>(c_app_text, a) or { panic(err.msg()) }
	assert app.name == 'Demo'
	assert app.version == 1
	assert app.scale == 2.0
	assert app.level == -3
	assert app.count == 1000
	assert app.mode == .release
	assert app.fullscr
	assert app.assets == ['a', 'b\\\\c']
	assert app.empty.len == 0
	assert app.stores.len == 2 && app.stores[0].alias == 'x' && app.stores[1].path == ''
	assert app.keystore.path == 'release.keystore'
	assert app.limits['cpu'] == 2 && app.limits['mem'] == 512 && app.limits.len == 3
	assert app.codes[1] == .debug && app.codes[-2] == .release && app.codes.len == 2
}

fn test_query_values() {
	a := mem.default_allocator()
	doc := query.parse_text(c_app_text, allocator: a) or { panic(err.msg()) }
	defer {
		doc.free()
	}
	assert doc.root().kind() == .struct
	assert doc.decls(context.temp_allocator).len == 12
	assert doc.value('limits').kind() == .map
	assert doc.value('limits.mem').int() == 512
	assert doc.value('codes').get('-2').enum_name() == 'release'
	assert doc.value('codes').get('-2').key_node().int() == -2
	assert doc.value("limits.'cpu'").int() == 2
	assert doc.value("limits.'a.b[0]'").int() == 3
	assert doc.value('limits."a.b[0]"').int() == 3
	assert doc.value('limits.a.b[0]').kind() == .null
	assert doc.value('limits."mem"').int() == 512
	assert doc.value('stores.[1]').kind() == .struct
	assert doc.value("stores[0].'alias'").string() == 'x'
	assert doc.value('limits."mem').kind() == .null
	assert doc.value('name').string() == 'Demo'
	assert doc.value('name').key == 'name'
	assert doc.value('level').int() == -3
	assert doc.value('scale').f64() == 2.0
	assert doc.value('mode').enum_name() == 'release'
	assert doc.value('empty').kind() == .array
	assert doc.value('stores').items(context.temp_allocator).len == 2
	assert doc.value('stores[0].alias').string() == 'x'
	assert doc.value('keystore').type_name() == 'Keystore'
	assert doc.value('keystore.path').pos().line == 11
	assert doc.value('keystore.path').source(context.temp_allocator) == "'release.keystore'"
	assert doc.value('no.such').kind() == .null
	assert doc.value('stores[5]').kind() == .null
	doc.value_opt('keystore.nope') or {
		assert err.msg() == 'no value at `keystore.nope`'
		keystore := doc.value('keystore').decode(Keystore{alias: 'default'}) or { panic(err.msg()) }
		assert keystore.path == 'release.keystore' && keystore.alias == 'default'
		app := doc.decode(App{version: 7, cache: 'kept'}) or { panic(err.msg()) }
		assert app.version == 7 && app.cache == 'kept' && app.name == 'Demo'
		return
	}
	assert false
}

fn test_query_program() {
	a := mem.default_allocator()
	doc := query.parse_text(c_main_text, allocator: a) or { panic(err.msg()) }
	defer {
		doc.free()
	}
	assert doc.value('version').string() == '1.2.0'
	assert doc.value('c_base').int() == 10
	assert doc.value('main').kind() == .fn_decl
	assert doc.value('build').kind() == .struct
	assert doc.value('build.n').int() == 1
	code := doc.value('build').first_non_literal() or { panic('no code') }
	assert code.key == 'c'
	assert code.source(context.temp_allocator) == 'c_base + 1'
	assert doc.non_decl_positions(context.temp_allocator).len == 1
	assert doc.format(context.temp_allocator) == c_main_text
	doc.value('build').decode(Build{}) or {
		assert err.msg() == '4: expected a literal, not code', err.msg()
		return
	}
	assert false
}

struct Build {
	n int
	c int
}

fn decode_error(text string) string {
	query.decode.<App>(text, mem.default_allocator()) or { return err.msg() }
	return ''
}

fn test_decode_errors() {
	assert decode_error("name :: 'x'\nnope :: 1") == '2: unknown field `nope`'
	assert decode_error('keystore :: Keystore{\n\tnope: 1\n}') == '2: unknown field `nope`'
	assert decode_error('cache :: 1') == '1: unknown field `cache`'
	assert decode_error("version :: '1'") == '1: expected an integer'
	assert decode_error('name :: 1') == '1: expected a string'
	assert decode_error('fullscr :: 1') == '1: expected `true` or `false`'
	assert decode_error('level :: 128') == '1: integer `128` does not fit in 8 bits'
	assert decode_error('level :: -129') == '1: integer `-129` does not fit in 8 bits'
	assert decode_error('count :: -1') == '1: expected a positive integer'
	assert decode_error('mode :: .fast') == '1: unknown enum value `.fast`'
	assert decode_error("mode :: 'debug'") == '1: expected an enum value, `.name`'
	assert decode_error("assets :: 'a'") == "1: expected an array, `['a', 'b']`"
	assert decode_error("keystore :: 'a'") == '1: expected a `Name{...}`'
	assert decode_error("limits :: ['a']") == "1: expected a map, `#{'a': 1}`"
	assert decode_error('limits :: #{1: 1}') == '1: expected a string'
	assert decode_error('limits :: #{k: 1}') == '1: expected a literal, not code'
	assert decode_error("name :: 'a\${b}'") == '1: expected a literal, not code'
	assert decode_error('name :: f()') == '1: expected a literal, not code'
	assert decode_error('assets :: []string{len: 2}') == '1: expected a literal, not code'
	assert decode_error('keystore :: Keystore{...other}') == '1: expected a literal, not code'
	assert decode_error('name :: @code.line') == '1: expected a literal, not code'
	assert decode_error('name :: (').contains('error')
}

fn test_load() {
	a := mem.default_allocator()
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_query_load_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	main_path := os.join_path_single(dir, 'main.w', a)
	os.write_file(main_path, "first :: 1\n\$load './more.w'\nlast :: 3\n", a) or { panic(err.msg()) }
	os.write_file(os.join_path_single(dir, 'more.w', a), 'middle :: Middle{n: 2}\n', a) or { panic(err.msg()) }

	plain := query.parse_file(main_path, allocator: a) or { panic(err.msg()) }
	assert plain.value('middle').kind() == .null
	assert plain.non_decl_positions(context.temp_allocator).len == 1
	plain.free()

	doc := query.parse_file(main_path, load: true, allocator: a) or { panic(err.msg()) }
	names := []string{@allocator: context.temp_allocator}
	for decl in doc.decls(context.temp_allocator) {
		names << decl.key
	}
	assert names == ['first', 'middle', 'last']
	assert doc.value('middle.n').int() == 2
	assert doc.path_of(doc.value('middle.n').pos()).ends_with('more.w')
	assert doc.non_decl_positions(context.temp_allocator).len == 0

	assert doc.format(context.temp_allocator) == "first :: 1\n\$load './more.w'\nlast :: 3\n"
	doc.free()

	os.write_file(os.join_path_single(dir, 'more.w', a), "\$load './main.w'\n", a) or { panic(err.msg()) }
	query.parse_file(main_path, load: true, allocator: a) or {
		assert err.msg().contains('cyclic `\$load`'), err.msg()
		return
	}
	assert false
}

c_self_versions :: ['1.0', '1.1'] // queried by `test_query_self`

// CHECKIDY-CHECK YOSELF BEFORE YOU BREAK YOSELF ...
fn test_query_self() {
	a := mem.default_allocator()
	doc := query.parse_file(@code.file_abs, allocator: a) or { panic(err.msg()) }
	defer {
		doc.free()
	}
	assert doc.value('test_query_self').kind() == .fn_decl
	assert doc.value('Mode').kind() == .enum_decl
	assert doc.value('Mode').fields(context.temp_allocator).len == 2
	assert doc.value('Mode.release').kind() == .enum_variant
	assert doc.value('App').kind() == .struct_decl
	assert doc.value('App').type_name() == 'App'
	assert doc.value('App.version').type_source(context.temp_allocator) == 'int'
	assert doc.value('App.version').decl_value().int() == 1
	assert doc.value('App.limits').type_source(context.temp_allocator) == '#[string]int'
	assert doc.value('App.cache').attributes(context.temp_allocator) == ['skip']
	assert doc.value('App.cache').source(context.temp_allocator) == 'cache string'
	assert doc.value('Keystore').source(context.temp_allocator) == 'struct Keystore {\n\tpath  string\n\talias string\n}'
	assert doc.value('Keystore').pos().line == 10
	assert doc.value('c_self_versions[1]').string() == '1.1'
	assert doc.value('c_self_versions').decode([]string{}) or { panic(err.msg()) } == c_self_versions
	assert doc.non_decl_positions(context.temp_allocator).len > 0
	source := os.read_file(@code.file_abs, context.temp_allocator) or { panic(err.msg()) }
	assert doc.format(context.temp_allocator) == source
}

fn test_query_decls() {
	a := mem.default_allocator()
	doc := query.parse_text("@[flag]
pub enum Color as u8 {
	red = 1
	green
}

union Value {
	i int
	f f64
}

struct Point {
	x int @[json: 'X'; required]
	y int = -1
}

@[deprecated]
pub alias Points = []Point

origin :: Point{}
", allocator: a) or { panic(err.msg()) }
	defer {
		doc.free()
	}
	t := context.temp_allocator
	assert doc.decls(t).len == 5
	assert doc.non_decl_positions(t).len == 0
	assert doc.value('Color').kind() == .enum_decl && doc.value('Color').is_pub()
	assert doc.value('Color').attributes(t) == ['flag']
	assert doc.value('Color.red').decl_value().int() == 1
	assert doc.value('Color.red').source(t) == 'red = 1'
	assert doc.value('Color.green').decl_value().kind() == .null
	assert doc.value('Color.green').source(t) == 'green'
	assert doc.value('Color.blue').kind() == .null
	assert doc.value('Value').kind() == .union_decl && !doc.value('Value').is_pub()
	assert doc.value('Value.f').type_source(t) == 'f64'
	assert doc.value('Point.x').attributes(t) == ["json: 'X'", 'required']
	assert doc.value('Point.y').source(t) == 'y int = -1'
	assert doc.value('Point.y').pos().line == 14
	assert doc.value('origin').kind() == .struct
	assert doc.value('Points').kind() == .alias_decl && doc.value('Points').is_pub()
	assert doc.value('Points').type_name() == 'Points'
	assert doc.value('Points').type_source(t) == '[]Point'
	assert doc.value('Points').attributes(t) == ['deprecated']
	assert doc.value('Points').source(t) == '@[deprecated]\npub alias Points = []Point'
	assert doc.value('Points').pos().line == 18
	found := doc.value('Point').first_non_literal() or { panic('a declaration is not a literal') }
	assert found.key == 'Point'
	doc.value('Point').decode(Point{}) or {
		assert err.msg() == '12: expected a literal, not a declaration', err.msg()

		assert doc.decode(Origin{}) or { panic(err.msg()) }.origin.y == 0
		return
	}
	assert false
}

struct Point {
	x int
	y int
}

struct Origin {
	origin Point
}

fn test_query_types() {
	a := mem.default_allocator()
	doc := query.parse_file(@code.file_abs, allocator: a) or { panic(err.msg()) }
	defer {
		doc.free()
	}
	limits := doc.value('App.limits').decl_type()
	assert limits.kind() == .map
	assert limits.key_type().kind() == .string && limits.key_type().name() == 'string'
	assert limits.value_type().is_integer() && limits.value_type().is_signed()
	assert limits.value_type().name() == 'int'
	assert limits.elem_type().kind() == .unknown
	count := doc.value('App.count').decl_type()
	assert count.kind() == .primitive && count.name() == 'u32' && count.is_integer() && !count.is_signed()
	assert doc.value('App.scale').decl_type().is_float()
	assert doc.value('App.fullscr').decl_type().name() == 'bool'
	keystore := doc.value('App.keystore').decl_type()
	assert keystore.kind() == .ident && keystore.name() == 'Keystore'
	assert keystore.decl().kind() == .struct_decl
	assert keystore.decl().value('alias').decl_type().kind() == .string
	stores := doc.value('App.stores').decl_type()
	assert stores.kind() == .array && stores.elem_type().decl().key == 'Keystore'
	assert stores.source(context.temp_allocator) == '[]Keystore'
	assert doc.value('App.mode').decl_type().decl().kind() == .enum_decl
	assert doc.value('App.name').decl_type().kind() == .string
	assert doc.value('Mode').decl_type().kind() == .unknown
	assert doc.value('c_self_versions').decl_type().kind() == .unknown

	shapes := query.parse_text('\$import os

struct Shapes {
	tags  [4]string
	sizes [c_n]int
	next  &Shape
	file  os.File
}

struct Shape {
	n int
}

alias Shapes2 = []Shapes
', allocator: a) or { panic(err.msg()) }
	defer {
		shapes.free()
	}
	tags := shapes.value('Shapes.tags').decl_type()
	assert tags.kind() == .fixed_array && tags.len() == 4 && tags.elem_type().kind() == .string
	assert shapes.value('Shapes.sizes').decl_type().len() == -1
	next := shapes.value('Shapes.next').decl_type()
	assert next.kind() == .ident && next.refs() == 1 && next.decl().kind() == .struct_decl
	file := shapes.value('Shapes.file').decl_type()
	assert file.kind() == .ident && file.name() == 'os.File' && file.decl().kind() == .null
	shapes_alias := shapes.value('Shapes2').decl_type()
	assert shapes_alias.kind() == .array && shapes_alias.elem_type().decl().key == 'Shapes'
}

fn test_query_fns() {
	a := mem.default_allocator()
	doc := query.parse_text("struct Pt {
	x int
}

// sum returns the sum of `values`.
@[inline]
pub fn sum(base int, values ...int) !int {
	return base
}

fn (p &Pt) moved(dx int) Pt {
	return Pt{x: p.x + dx}
}

fn (p Pt) str() string {
	return ''
}

fn main() {}

handler :: fn () {}
", allocator: a) or { panic(err.msg()) }
	defer {
		doc.free()
	}
	t := context.temp_allocator
	sum := doc.value('sum')
	assert sum.kind() == .fn_decl && sum.is_pub()
	assert sum.attributes(t) == ['inline']
	assert sum.receiver().kind() == .null
	assert sum.fields(t).len == 2
	assert sum.value('base').decl_type().name() == 'int'
	assert !sum.value('base').is_variadic()
	values := sum.value('values')
	assert values.kind() == .fn_param && values.is_variadic()
	assert values.decl_type().kind() == .array && values.decl_type().elem_type().name() == 'int'
	assert values.source(t) == 'values ...int'
	assert values.pos().line == 7
	assert sum.return_type().kind() == .result && sum.return_type().elem_type().name() == 'int'
	assert sum.signature(t) == 'pub fn sum(base int, values ...int) !int'
	assert sum.pos().line == 7

	moved := doc.value('moved')
	assert moved.receiver().key == 'p' && moved.receiver().decl_type().refs() == 1
	assert moved.receiver().decl_type().decl().key == 'Pt'
	assert moved.fields(t).len == 1 && moved.value('p').kind() == .null
	assert moved.return_type().decl().kind() == .struct_decl
	assert moved.signature(t) == 'fn (p &Pt) moved(dx int) Pt'
	assert moved.source(t).starts_with('fn (p &Pt) moved(dx int) Pt {')

	assert doc.value('main').signature(t) == 'fn main()'
	assert doc.value('main').return_type().kind() == .unknown
	assert doc.value('handler').kind() == .code

	methods := doc.value('Pt').methods(t)
	assert methods.len == 2 && methods[0].key == 'moved' && methods[1].key == 'str'
	assert doc.value('sum').methods(t).len == 0

	found := doc.value('sum').first_non_literal() or { panic('a fn is not a literal') }
	assert found.key == 'sum'
	doc.value('sum').decode(0) or {
		assert err.msg() == '7: expected a literal, not a declaration', err.msg()
		return
	}
	assert false
}
