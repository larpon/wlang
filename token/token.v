// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module token

import w

pub struct Token {
	pos w.Pos
pub:
	kind   Kind // the token number/enum; for quick comparisons
	lexeme string
}

pub fn (t Token) flat() string {
	return 'line: ${t.pos.line} ${t.kind} "${t.lexeme.trim_space()}"'
}

pub fn (t Token) pos() w.Pos {
	return w.Pos{
		...t.pos
		len: t.lexeme.len
	}
}

// TODO: V why this all of a sudden? Because of using Kind.from()???
pub fn (t Token) msg() string {
	return 'what?!'
}

// TODO: V why this all of a sudden?
pub fn (t Token) code() int {
	return 0
}

const c_keyword_kinds = build_keyword_kinds()

fn build_keyword_kinds() map[string]Kind {
	mut m := map[string]Kind{}
	$for value in Kind.values {
		if value.name.starts_with('key_') {
			m[value.name[4..]] = value.value
		}
	}
	return m
}

pub fn keyword_kind(lexeme string) ?Kind {
	return c_keyword_kinds[lexeme] or { return none }
}

pub fn make(kind Kind, lexeme string, pos w.Pos) Token {
	return Token{
		kind:   kind
		lexeme: lexeme
		pos:    w.Pos{
			...pos
			len: lexeme.len
		}
	}
}

pub fn eof() Token {
	return Token{
		kind: .eof
	}
}

pub fn unknown() Token {
	return Token{
		kind: .unknown
	}
}

pub fn error(msg string) Token {
	return Token{
		kind:   .error
		lexeme: msg
	}
}

pub enum Kind as u16 {
	unknown
	error
	eof
	whitespace // ' '
	// str        // '"hello world"'
	ident                // var_1
	number               // 123
	string               // 'foo'
	string_interpolation // 'name=${user.name}'
	rune                 // `A` - rune
	plus                 // +
	dash                 // -
	star                 // *
	slash                // /
	mod                  // %
	xor                  // ^
	pipe                 // |
	plus_plus            // ++
	dash_dash            // --
	and                  // &&
	or                   // ||
	not                  // !
	bit_not              // ~
	question             // ?
	comma                // ,
	semicolon            // ;
	colon                // :
	arrow                // <-
	amp                  // &
	hash                 // #
	dollar               // $
	at                   // @
	//	str_dollar // '${'
	left_shift           // <<
	right_shift          // >>
	unsigned_right_shift // >>>
	not_in               // !in
	// not_is                      // !is
	assign                      // =
	decl_assign                 // :=
	colon_colon                 // ::
	plus_assign                 // +=
	dash_assign                 // -=
	slash_assign                // /=
	star_assign                 // *=
	xor_assign                  // ^=
	mod_assign                  // %=
	or_assign                   // |=
	and_assign                  // &=
	right_shift_assign          // >>=
	left_shift_assign           // <<=
	unsigned_right_shift_assign // >>>=
	boolean_and_assign          // &&=
	boolean_or_assign           // ||=
	lcbr                        // {
	rcbr                        // }
	lpar                        // (
	rpar                        // )
	lsbr                        // [
	// nilsbr                      // #[
	rsbr     // ]
	eq       // ==
	ne       // !=
	gt       // >
	lt       // <
	ge       // >=
	le       // <=
	comment  // or /* */
	nl       // newline
	dot      // .
	dot_dot  // ..
	ellipsis // ...
	keywords_begin
	key_alias
	key_as
	// key_asm
	key_assert
	// key_atomic
	key_break
	key_chan
	key_continue
	key_defer
	key_else
	key_enum
	key_false
	key_for
	key_fn
	// key_global
	// key_go
	// key_goto
	key_if
	// key_import
	key_in
	// key_interface
	// key_implements
	// key_is
	key_match
	// key_module
	key_nil
	// key_shared
	// key_lock
	// key_rlock
	key_none
	key_return
	key_select
	// key_like
	// key_ilike
	// key_sizeof
	// key_isreftype
	// key_likely
	// key_unlikely
	// key_offsetof
	key_struct
	key_true
	// key_type
	// key_typeof
	// key_dump
	key_or
	key_union
	key_pub
	// key_static
	// key_volatile
	key_context
	key_push_context
	// key_unsafe
	key_spawn
	keywords_end
	_end_
}

// const c_kind_keyword_begin = u16(Kind.keywords_begin)
// const c_kind_keyword_end = u16(Kind.keywords_end)

// const _ = validate_keywords()

fn init() {
	// TODO: Validating keywords, this should all be done at compile time some day...
	for kind_u16 in u16(Kind.keywords_begin) + 1 .. u16(Kind.keywords_end) {
		kind := Kind.from(kind_u16) or {
			panic('entry at ${kind_u16} could not be converted via Kind.from. This is a V language bug')
		}
		_ := w.Keyword.from(kind.str().all_after('key_')) or {
			panic('could not convert to w.Keyword from ${kind}')
		}
	}
}

// is_keyword returns `true` if `k` is a keyword kind.
pub fn (k Kind) is_keyword() bool {
	return u16(k) > u16(Kind.keywords_begin) && u16(k) < u16(Kind.keywords_end)
}

// is_cmp_operator returns `true` if `k` is a comparison operator kind (`==`, `!=`, `<`, `<=`, `>`, `>=`).
pub fn (k Kind) is_cmp_operator() bool {
	return k in [.eq, .ne, .lt, .le, .gt, .ge]!
}

// is_arith_operator returns `true` if `k` is an arithmetic operator kind (`+`, `-`, `*`, `/`, `%`).
pub fn (k Kind) is_arith_operator() bool {
	return k in [.plus, .dash, .star, .slash, .mod]!
}

// pub enum BindingPower {
// 	default
// 	comma
// 	assignment
// 	logical
// 	relational
// 	additive
// 	multiplicative
// 	unary
// 	call
// 	member // fields / methods
// 	primary
// }

// Representation of highest and lowest precedence
pub enum Precedence {
	lowest
	assign  // = += -= *= /=
	cond    // || &&
	in_as   // in !in
	eq      // == !=
	ltgt    // > < >= <=
	sum     // + - | ^
	product // * / % << >> >>> &
	prefix  // -X !X
	postfix // ++ --
	call    // func(X) or foo.method(X)
	index   // array[index], map[key]
	highest
}

// precedence returns a tokens precedence.
@[inline]
pub fn (t Token) precedence() Precedence {
	return t.kind.precedence()
}

// precedence returns the precedence of the given token `kind`.
@[inline]
pub fn (k Kind) precedence() Precedence {
	return match k {
		.lsbr {
			.index
		}
		// .nilsbr { .index }
		.dot, .lpar {
			.call
		}
		// `++` | `--` | `?`
		.plus_plus, .dash_dash {
			.postfix
		}
		// .question { .postfix }
		// `*` |  `/` | `%` | `&` | `<<` | `>>` | `>>>`
		.star, .slash, .mod, .amp, .left_shift, .right_shift, .unsigned_right_shift {
			// Shifts bind like `*`, tighter than `|`/`^`/`+`/`-`
			.product
		}
		.arrow {
			.product
		}
		// `+` |  `-` |  `|` | `^`
		.plus, .dash, .pipe, .xor {
			.sum
		}
		// `==` | `!=` | `<` | `<=` | `>` | `>=` | `like`
		.eq, .ne {
			.eq
		}
		// .key_like, .key_ilike { .eq }
		.lt, .le, .gt, .ge {
			.ltgt
		}
		// `=` | `+=` | ...
		.assign, .plus_assign, .dash_assign, .star_assign, .slash_assign, .xor_assign, .mod_assign {
			.assign
		}
		.or_assign, .and_assign {
			.assign
		}
		// <<= | *= | ...
		.left_shift_assign, .right_shift_assign, .unsigned_right_shift_assign, .boolean_or_assign,
		.boolean_and_assign {
			.assign
		}
		// .mult_assign { .assign }
		.key_in, .not_in {
			.in_as
		}
		// .key_as, .key_is, .not_is { .in_as }
		.and, .or {
			.cond
		}
		else {
			.lowest
		}
	}
}
