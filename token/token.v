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
	// question   // ?
	comma      // ,
	semi_colon // ;
	colon      // :
	// arrow      // <-
	amp // &
	// hash       // #
	// dollar     // $
	at // @
	//	str_dollar // '${'
	left_shift           // <<
	right_shift          // >>
	unsigned_right_shift // >>>
	// not_in                      // !in
	// not_is                      // !is
	assign       // =
	decl_assign  // :=
	colon_colon  // ::
	plus_assign  // +=
	dash_assign  // -=
	slash_assign // /=
	star_assign  // *=
	// xor_assign                  // ^=
	// mod_assign                  // %=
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
	rsbr    // ]
	eq      // ==
	ne      // !=
	gt      // >
	lt      // <
	ge      // >=
	le      // <=
	comment // or /* */
	nl      // newline
	dot     // .
	dot_dot // ..
	// ellipsis // ...
	keywords_begin
	// key_as
	// key_asm
	key_assert
	// key_atomic
	key_break
	key_continue
	key_defer
	key_else
	key_enum
	key_false
	key_for
	key_fn
	// key_global
	key_go
	key_goto
	key_if
	key_import
	key_in
	key_interface
	key_implements
	// key_is
	key_match
	key_module
	key_mut
	key_nil
	// key_shared
	// key_lock
	// key_rlock
	key_none
	key_return
	// key_select
	// key_like
	// key_ilike
	key_sizeof
	// key_isreftype
	// key_likely
	// key_unlikely
	// key_offsetof
	key_struct
	key_true
	key_type
	// key_typeof
	// key_dump
	key_or
	key_union
	// key_pub
	// key_static
	// key_volatile
	key_unsafe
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

// pub fn (k Kind) is_keyword() bool {
// 	return k.str().all_after('key_') in w.keywords
// }
//
// pub fn Kind.is_keyword(potential_keyword string) bool {
// 	return potential_keyword in w.keywords
// }

// Representation of highest and lowest precedence
pub enum Precedence {
	lowest
	cond // OR or AND
	// in_as
	assign  // =
	eq      // == or !=
	sum     // + - | ^
	product // * / << >> >>> &
	prefix  // -X or !X
	postfix // ++ or --
	call    // func(X) or foo.method(X)
	index   // array[index], map[key]
	highest
}

pub fn build_precedences() []Precedence {
	mut p := []Precedence{len: int(Kind._end_), init: Precedence.lowest}
	p[Kind.lsbr] = .index
	// p[Kind.nilsbr] = .index
	p[Kind.dot] = .call
	p[Kind.lpar] = .call
	// `++` | `--` | `?`
	p[Kind.plus_plus] = .postfix
	p[Kind.dash_dash] = .postfix
	// p[Kind.question] = .postfix
	// `*` |  `/` | `%` | `<<` | `>>` | `>>>` | `&`
	p[Kind.star] = .product
	p[Kind.slash] = .product
	p[Kind.mod] = .product
	p[Kind.left_shift] = .product
	p[Kind.right_shift] = .product
	p[Kind.unsigned_right_shift] = .product
	p[Kind.amp] = .product
	// p[Kind.arrow] = .product
	// `+` |  `-` |  `|` | `^`
	p[Kind.plus] = .sum
	p[Kind.dash] = .sum
	p[Kind.pipe] = .sum
	// p[Kind.xor] = .sum
	// `==` | `!=` | `<` | `<=` | `>` | `>=` | `like`
	p[Kind.eq] = .eq
	p[Kind.ne] = .eq
	p[Kind.lt] = .eq
	p[Kind.le] = .eq
	p[Kind.gt] = .eq
	p[Kind.ge] = .eq
	// p[Kind.key_like] = .eq
	// p[Kind.key_ilike] = .eq
	// `=` | `+=` | ...
	p[Kind.assign] = .assign
	p[Kind.plus_assign] = .assign
	p[Kind.dash_assign] = .assign
	p[Kind.star_assign] = .assign
	p[Kind.slash_assign] = .assign
	// p[Kind.mod_assign] = .assign
	p[Kind.or_assign] = .assign
	p[Kind.and_assign] = .assign
	// <<= | *= | ...
	p[Kind.left_shift_assign] = .assign
	p[Kind.right_shift_assign] = .assign
	p[Kind.unsigned_right_shift_assign] = .assign
	// p[Kind.mult_assign] = .assign
	// p[Kind.xor_assign] = .assign
	p[Kind.boolean_or_assign] = .assign
	p[Kind.boolean_and_assign] = .assign
	// p[Kind.key_in] = .in_as
	// p[Kind.not_in] = .in_as
	// p[Kind.key_as] = .in_as
	// p[Kind.key_is] = .in_as
	// p[Kind.not_is] = .in_as
	p[Kind.or] = .cond
	p[Kind.and] = .cond
	return p
}

const precedences = build_precedences()

// precedence returns a tokens precedence if defined, otherwise 0
@[direct_array_access; inline]
pub fn (t Token) precedence() Precedence {
	return precedences[t.kind]
}

// precedence returns the precedence of the given token `kind` if defined, otherwise 0
@[direct_array_access; inline]
pub fn (k Kind) precedence() Precedence {
	return precedences[k]
}
