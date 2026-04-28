import w.asserts
import w.token { Kind }

fn test_alias_keyword_token_kind() {
	code_and_expected := {
		'alias':              [Kind.key_alias]
		'alias UInt32 = u32': [Kind.key_alias, .ident, .assign, .ident]
		'alias rune = u32':   [Kind.key_alias, .ident, .assign, .ident]
		'aliased':            [Kind.ident] // identifier prefix must not be tokenized as keyword
	}
	asserts.expect_token_kind(code_and_expected, [Kind.whitespace, .nl, .eof])!
}
