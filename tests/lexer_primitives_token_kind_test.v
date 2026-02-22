import w.asserts
import w.token { Kind }

fn test_primitive_token_kind() {
	code_and_expected := {
		'v :u8: 1':  [Kind.ident, .colon, .ident, .colon, .number]
		'v :u16: 1': [Kind.ident, .colon, .ident, .colon, .number]
	}
	asserts.expect_token_kind(code_and_expected, [Kind.whitespace, .eof])!
}
