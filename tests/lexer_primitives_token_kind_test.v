import w.asserts
import w.token { Kind }

fn test_primitive_token_kind() {
	code_and_expected := {
		'a :u8: 1':      [Kind.ident, .colon, .ident, .colon, .number]
		'b :u16: 1':     [Kind.ident, .colon, .ident, .colon, .number]
		'c :rune: `a`':  [Kind.ident, .colon, .ident, .colon, .rune]
		'd :rune: `🌎`': [Kind.ident, .colon, .ident, .colon, .rune]
	}
	asserts.expect_token_kind(code_and_expected, [Kind.whitespace, .eof])!
}
