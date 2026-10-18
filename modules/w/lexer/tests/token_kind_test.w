$import mem
$import w.token

$load './lexer_test_helpers.w'

c_arena_cap :: u64(16 * 1024 * 1024)

fn test_token_kind_with_whitespace() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	ignore := []token.Kind{}
	assert token_kinds('=+(){},;', ignore, a) == [token.Kind.assign, .plus, .lpar, .rpar, .lcbr, .rcbr, .comma, .semicolon, .eof]
	assert token_kinds('aa;bb + cc', ignore, a) == [token.Kind.ident, .semicolon, .ident, .whitespace, .plus, .whitespace, .ident, .eof]
	assert token_kinds('(1 + 2) < 4', ignore, a) == [
		token.Kind.lpar, .number, .whitespace, .plus, .whitespace, .number,
		.rpar, .whitespace, .lt, .whitespace, .number, .eof,
	]
}

fn test_token_kind_without_whitespace() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	ignore := [token.Kind.whitespace, .eof]
	assert token_kinds('=+(){},;', ignore, a) == [token.Kind.assign, .plus, .lpar, .rpar, .lcbr, .rcbr, .comma, .semicolon]
	assert token_kinds('aa;bb + cc', ignore, a) == [token.Kind.ident, .semicolon, .ident, .plus, .ident]
	assert token_kinds('(1 + 2) < 4', ignore, a) == [token.Kind.lpar, .number, .plus, .number, .rpar, .lt, .number]
	assert token_kinds(r'`\``', ignore, a) == [token.Kind.rune]
	assert token_kinds(r'`\```\``', ignore, a) == [token.Kind.rune, .rune]
}

fn test_token_kind_with_code() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	ignore := [token.Kind.whitespace, .nl, .eof]
	code := 'five := 5
ten := 10

add :: fn(x int, y int) int {
  return x + y
}

result :: add(five, ten)
!-/ *5;
5 < 10 > 5

if 5 < 10 {
	return true
} else if 6 < -11 {
  return false
} else {
	return false
}

10 == 10
10 != 9
"foobar"
\'foo bar\'
[1, 2]
{"foo": "bar"}'
	assert token_kinds(code, ignore, a) == [
		token.Kind.ident, // five
		.decl_assign, // :=
		.number, // 5
		.ident, // ten
		.decl_assign, // :=
		.number, // 10
		.ident, // add
		.colon_colon, // ::
		.key_fn, // fn
		.lpar, // (
		.ident, // x
		.ident, // int
		.comma, // ,
		.ident, // y
		.ident, // int
		.rpar, // )
		.ident, // int
		.lcbr, // {
		.key_return, // return
		.ident, // x
		.plus, // +
		.ident, // y
		.rcbr, // }
		.ident, // result
		.colon_colon, // ::
		.ident, // add
		.lpar, // (
		.ident, // five
		.comma, // ,
		.ident, // ten
		.rpar, // )
		.not, // !
		.dash, // -
		.slash, // /
		.star, // *
		.number, // 5
		.semicolon, // ;
		.number, // 5
		.lt, // <
		.number, // 10
		.gt, // >
		.number, // 5
		.key_if, // if
		.number, // 5
		.lt, // <
		.number, // 10
		.lcbr, // {
		.key_return, // return
		.key_true, // true
		.rcbr, // }
		.key_else, // else
		.key_if, // if
		.number, // 6
		.lt, // <
		.dash, // -
		.number, // 11
		.lcbr, // {
		.key_return, // return
		.key_false, // false
		.rcbr, // }
		.key_else, // else
		.lcbr, // {
		.key_return, // return
		.key_false, // false
		.rcbr, // }
		.number, // 10
		.eq, // ==
		.number, // 10
		.number, // 10
		.ne, // !=
		.number, // 9
		.string, // "foobar"
		.string, // 'foo bar'
		.lsbr, // [
		.number, // 1
		.comma, // ,
		.number, // 2
		.rsbr, // ]
		.lcbr, // {
		.string, // "foo"
		.colon, // :
		.string, // "bar"
		.rcbr, // }
	]
}
