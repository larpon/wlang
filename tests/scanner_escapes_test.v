import w.asserts
import w.token { Kind }

fn test_token_kind_without_whitespace() {
	code_and_expected := {
		'"\'"':       [Kind.string]
		'\'"\'':      [Kind.string]
		'\'"\'\'"\'': [Kind.string, .string]
		'"\'""\'"':   [Kind.string, .string]
		r'`\``':      [Kind.rune]
	}
	asserts.expect_token_kind(code_and_expected, [Kind.whitespace, .eof])!
}
