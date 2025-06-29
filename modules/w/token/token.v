module token

import w

pub const empty = Literal{}

pub struct Literal {
}

pub struct Token {
pub:
	kind    Kind // the token number/enum; for quick comparisons
	lexeme  string
	literal Literal // literal representation of the token // TODO: is this necessary??? Probably not.
	pos     w.Pos
}

pub fn (t Token) flat() string {
	return '${t.kind} "${t.lexeme}" line: ${t.pos.line}'
}

pub fn make(kind Kind, lexeme string, literal Literal, pos w.Pos) Token {
	return Token{
		kind:    kind
		lexeme:  lexeme
		literal: literal
		pos:     pos
	}
	// return Token.make(kind,lexeme,literal,pos)
}

pub enum Kind {
	unknown
	eof
	whitespace // ' '
	// str        // '"hello world"'
	ident  // var_1
	number // 123
	string // 'foo'
	// str_inter  // 'name=$user.name'
	rune       // `A` - rune
	plus       // +
	dash       // -
	star       // *
	slash      // /
	mod        // %
	xor        // ^
	pipe       // |
	plus_plus  // ++
	dash_dash  // --
	and        // &&
	or         // ||
	not        // !
	bit_not    // ~
	question   // ?
	comma      // ,
	semi_colon // ;
	colon      // :
	arrow      // <-
	amp        // &
	hash       // #
	dollar     // $
	at         // @
	//	str_dollar // '${'
	left_shift                  // <<
	right_shift                 // >>
	unsigned_right_shift        // >>>
	not_in                      // !in
	not_is                      // !is
	assign                      // =
	decl_assign                 // :=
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
	nilsbr                      // #[
	rsbr                        // ]
	eq // ==
	ne // !=
	gt // >
	lt // <
	ge // >=
	le // <=
	comment
	nl
	dot      // .
	dot_dot  // ..
	ellipsis // ...
	keyword_beg
	// key_as
	// key_asm
	key_assert
	// key_atomic
	key_break
	key_const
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
	keyword_end
	_end_
}

pub fn (k Kind) is_keyword() bool {
	return k.str().all_after('key_') in w.keywords
}

pub fn Kind.is_keyword(potential_keyword string) bool {
	return potential_keyword in w.keywords
}

pub fn Kind.to_keyword(keyword string) ?Kind {
	return match keyword {
		// 'as' { Kind.key_as }
		// 'asm' { Kind.key_asm }
		'assert' { Kind.key_assert }
		// 'atomic' { Kind.key_atomic }
		'break' { Kind.key_break }
		'const' { Kind.key_const }
		'continue' { Kind.key_continue }
		'defer' { Kind.key_defer }
		'else' { Kind.key_else }
		'enum' { Kind.key_enum }
		'false' { Kind.key_false }
		'for' { Kind.key_for }
		'fn' { Kind.key_fn }
		// 'global' { Kind.key_global }
		'go' { Kind.key_go }
		'goto' { Kind.key_goto }
		'if' { Kind.key_if }
		'import' { Kind.key_import }
		'in' { Kind.key_in }
		'interface' { Kind.key_interface }
		'implements' { Kind.key_implements }
		// 'is' { Kind.key_is }
		'match' { Kind.key_match }
		'module' { Kind.key_module }
		'mut' { Kind.key_mut }
		'nil' { Kind.key_nil }
		// 'shared' { Kind.key_shared }
		// 'lock' { Kind.key_lock }
		// 'rlock' { Kind.key_rlock }
		'none' { Kind.key_none }
		'return' { Kind.key_return }
		// 'select' { Kind.key_select }
		// 'like' { Kind.key_like }
		// 'ilike' { Kind.key_ilike }
		'sizeof' { Kind.key_sizeof }
		// 'isreftype' { Kind.key_isreftype }
		// 'likely' { Kind.key_likely }
		// 'unlikely' { Kind.key_unlikely }
		// 'offsetof' { Kind.key_offsetof }
		'struct' { Kind.key_struct }
		'true' { Kind.key_true }
		'type' { Kind.key_type }
		// 'typeof' { Kind.key_typeof }
		// 'dump' { Kind.key_dump }
		'or' { Kind.key_or }
		'union' { Kind.key_union }
		// 'pub' { Kind.key_pub }
		// 'static' { Kind.key_static }
		// 'volatile' { Kind.key_volatile }
		'unsafe' { Kind.key_unsafe }
		'spawn' { Kind.key_spawn }
		else { none }
	}
}
