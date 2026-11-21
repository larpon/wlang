$test {
	w_flags: -d complete_setup=init
}
$import complete

fn test_setup_word_define() {
	assert complete.setup_word() == 'init'
	app_completion := complete.Command{
		name: 'app'
	}
	script := app_completion.complete(['init', 'bash']) or { panic(err.msg()) }
	assert script.contains('source <(app complete init bash)')
	usage := app_completion.complete(['setup', 'bash']) or { err.msg() }
	assert usage == 'usage: app complete init [bash|zsh|fish|powershell]'
	for shell in complete.c_supported_shells {
		out := app_completion.setup_script(shell) or { panic(err.msg()) }
		assert out.contains('app complete init ${shell}')
	}
}
