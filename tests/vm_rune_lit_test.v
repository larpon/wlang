import w.asserts
import w.bytecode
import w.vm

const m = &vm.Memory{}

fn test_rune_literal_values() {
	code_and_result := {
		'` `':             m.make_value(rune(` `))
		'`a`':             m.make_value(rune(97))
		'`b`':             m.make_value(rune(98))
		'`Z`':             m.make_value(rune(90))
		'`🌍`':            m.make_value(rune(0x1F30D))
		'`\\n`':           m.make_value(rune(10))
		'`\\\``':          m.make_value(rune(`\``))
		'r :: `a`; r':     m.make_value(rune(97))
		'r :rune= `a`; r': m.make_value(rune(97))
	}
	asserts.expect_last_popped_value(code_and_result)!
}
