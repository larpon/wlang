module token

pub const empty = Literal{}

pub struct Literal {
}

pub struct Token {
pub:
	kind    Kind // the token number/enum; for quick comparisons
	lexeme  string
	literal Literal // literal representation of the token
	pos     Pos
}

pub fn (t Token) str() string {
	return '${t.kind} "${t.lexeme}"'
}

// pub fn Token.make(kind Kind, lexeme string, literal Literal, pos Pos) Token {
// 	return Token{
// 		kind:    kind
// 		lexeme:  lexeme
// 		literal: literal
// 		pos:     pos
// 	}
// }

pub fn make(kind Kind, lexeme string, literal Literal, pos Pos) Token {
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
	str        // '"hello world"'
	ident      // var_1
	number     // 123
	string     // 'foo'
	str_inter  // 'name=$user.name'
	chartoken  // `A` - rune
	plus       // +
	minus      // -
	mul        // *
	div        // /
	mod        // %
	xor        // ^
	pipe       // |
	inc        // ++
	dec        // --
	and        // &&
	logical_or // ||
	not        // !
	bit_not    // ~
	question   // ?
	comma      // ,
	semicolon  // ;
	colon      // :
	arrow      // <-
	amp        // &
	hash       // #
	dollar     // $
	at         // @
	str_dollar
	left_shift                  // <<
	right_shift                 // >>
	unsigned_right_shift        // >>>
	not_in                      // !in
	not_is                      // !is
	assign                      // =
	decl_assign                 // :=
	plus_assign                 // +=
	minus_assign                // -=
	div_assign                  // /=
	mult_assign                 // *=
	xor_assign                  // ^=
	mod_assign                  // %=
	or_assign                   // |=
	and_assign                  // &=
	right_shift_assign          // <<=
	left_shift_assign           // >>=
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
	dotdot   // ..
	ellipsis // ...
	// keyword_beg
	// key_as
	// key_asm
	// key_assert
	// key_atomic
	// key_break
	// key_const
	// key_continue
	// key_defer
	// key_else
	// key_enum
	// key_false
	// key_for
	// key_fn
	// key_global
	// key_go
	// key_goto
	// key_if
	// key_import
	// key_in
	// key_interface
	// key_is
	// key_match
	// key_module
	// key_mut
	// key_nil
	// key_shared
	// key_lock
	// key_rlock
	// key_none
	// key_return
	// key_select
	// key_like
	// key_ilike
	// key_sizeof
	// key_isreftype
	// key_likely
	// key_unlikely
	// key_offsetof
	// key_struct
	// key_true
	// key_type
	// key_typeof
	// key_dump
	// key_orelse
	// key_union
	// key_pub
	// key_static
	// key_volatile
	// key_unsafe
	// key_spawn
	// key_implements
	// keyword_end
	_end_
}
