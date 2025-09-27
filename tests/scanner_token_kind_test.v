import w.scanner
import w.token

fn expect_token_kind(tests map[string][]token.Kind, ignore []token.Kind) ! {
	for code, v in tests {
		source_code := code
		file_path := '<`${code}`>'

		mut s := scanner.make(source: source_code, file: file_path)
		tokens := s.scan_all()
		if s.errors.len > 0 {
			mut errors := ''
			for e in s.errors {
				errors += e.msg() + '\n'
			}
			return error(errors.trim('\n'))
		}

		test_token_kinds := v
		mut filtered_tokens := []token.Token{}
		for token in tokens {
			$if debug_dump ? {
				dump(token.flat())
			}

			if token.kind !in ignore {
				filtered_tokens << token
			}
		}

		assert test_token_kinds.len > 0
		is_same_size := test_token_kinds.len == filtered_tokens.len
		if !is_same_size {
			for i, token in filtered_tokens {
				test_kind := test_token_kinds[i] or {
					return error('equivalent input token could not be found for `${token.kind}` (${token.lexeme}) at index ${i}.
details: `tests` kinds: ${test_token_kinds}. Expected token kinds: ${filtered_tokens.map(it.kind)}.\ncode: ${code}')
				}
				if test_kind != token.kind {
					eprintln('input `${test_kind}` does not match `${token.kind}` at index ${i}')
				}
			}
		}
		assert is_same_size, 'tests and filtered tokens are not the same size'
		for i, token in filtered_tokens {
			assert test_token_kinds[i] == token.kind, 'for `${code}`'
		}
	}
}

fn test_token_kind_with_whitespace() {
	code_and_expected := {
		'=+(){},;':    [token.Kind.assign, .plus, .lpar, .rpar, .lcbr, .rcbr, .comma, .semicolon,
			.eof]
		'aa;bb + cc':  [token.Kind.ident, .semicolon, .ident, .whitespace, .plus, .whitespace,
			.ident, .eof]
		'(1 + 2) < 4': [token.Kind.lpar, .number, .whitespace, .plus, .whitespace, .number, .rpar,
			.whitespace, .lt, .whitespace, .number, .eof]
	}
	expect_token_kind(code_and_expected, [])!
}

fn test_token_kind_without_whitespace() {
	code_and_expected := {
		'=+(){},;':    [token.Kind.assign, .plus, .lpar, .rpar, .lcbr, .rcbr, .comma, .semicolon]
		'aa;bb + cc':  [token.Kind.ident, .semicolon, .ident, .plus, .ident]
		'(1 + 2) < 4': [token.Kind.lpar, .number, .plus, .number, .rpar, .lt, .number]
		r'`\``':       [token.Kind.rune]
		r'`\```\``':   [token.Kind.rune, .rune]
	}
	expect_token_kind(code_and_expected, [token.Kind.whitespace, .eof])!
}

fn test_token_kind_with_code() {
	code_and_expected := {
		'five := 5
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
{"foo": "bar"}': [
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
	expect_token_kind(code_and_expected, [
		token.Kind.whitespace,
		.nl,
		.eof,
	])!
}
