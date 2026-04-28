import w.asserts
import w.bytecode { Value }

fn test_rune_literal_values() {
	code_and_result := {
		'` `':             Value(rune(` `))
		'`a`':             Value(rune(97))
		'`b`':             Value(rune(98))
		'`Z`':             Value(rune(90))
		'`🌍`':            Value(rune(0x1F30D))
		'`\\n`':           Value(rune(10))
		'`\\\``':          Value(rune(`\``))
		'r :: `a`; r':     Value(rune(97))
		'r :rune= `a`; r': Value(rune(97))
	}
	asserts.expect_last_popped_value(code_and_result)!
}
