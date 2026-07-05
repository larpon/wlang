import w.asserts { ErrorMatch }

fn test_assert_backtrace_script_level() {
	asserts.expect_errors({
		'assert false':  ErrorMatch{
			error:            '<memory>:0:0: error: assert failed in "<program>"\nstack trace:\n[line 1] in script'
			pass_at:          97
			enable_backtrace: true
		}
		'assert 1 == 2': ErrorMatch{
			error:            '<memory>:0:0: error: assert failed in "<program>"\nstack trace:\n[line 1] in script'
			pass_at:          97
			enable_backtrace: true
		}
	})!
}

fn test_assert_backtrace_single_fn() {
	asserts.expect_errors({
		'fn foo() { assert false }\nfoo()': ErrorMatch{
			error:            '<memory>:0:0: error: assert failed in "foo"\nstack trace:\n[line 1] in foo()\n[line 2] in script'
			pass_at:          97
			enable_backtrace: true
		}
	})!
}

fn test_assert_backtrace_nested_fns() {
	asserts.expect_errors({
		'fn foo() { assert false }\nfn bar() { foo() }\nbar()': ErrorMatch{
			error:            '<memory>:0:0: error: assert failed in "foo"\nstack trace:\n[line 1] in foo()\n[line 2] in bar()\n[line 3] in script'
			pass_at:          97
			enable_backtrace: true
		}
	})!
}
