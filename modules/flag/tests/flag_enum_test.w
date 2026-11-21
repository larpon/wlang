$import flag

enum Mode {
	debug
	release
	size_opt
}

struct Options {
	mode   Mode @[short: m; xdoc: 'Build mode']
	checks []Mode
	name   string
}

fn test_enum_field() {
	m := flag.to_struct.<Options>(['-m', 'release', '--checks=debug', '--checks=size_opt', '--name=x'])!
	assert m.res.mode == .release
	assert m.res.checks == [Mode.debug, .size_opt]
	assert m.res.name == 'x'
	defaults := flag.to_struct.<Options>(['--name=y'])!
	assert defaults.res.mode == .debug
	assert defaults.res.checks.len == 0
	w_style := flag.to_struct.<Options>(['-mode', 'size_opt'], style: .w)!
	assert w_style.res.mode == .size_opt
}

fn parse_error(input []string) string {
	flag.to_struct.<Options>(input) or { return err.msg() }
	return ''
}

fn test_enum_field_errors() {
	unknown := parse_error(['--mode=fast'])
	assert unknown == 'value `fast` from flag `--mode=fast` is not any of `debug`, `release`, `size_opt`'
	unknown_elem := parse_error(['--checks=slow'])
	assert unknown_elem == 'value `slow` from flag `--checks=slow` is not any of `debug`, `release`, `size_opt`'
	missing := parse_error(['-m'])
	assert missing.contains('needs an argument')
}

fn test_enum_field_doc() {
	doc := flag.to_doc(Options{},
		options: flag.DocOptions{
			compact: true
		}
	)!
	assert doc == [
		'',
		'Options:',
		'  -m, --mode <debug|release|size_opt>',
		'                            Build mode',
		'  --checks <debug|release|size_opt> (allowed multiple times)',
		'  --name <string>',
	].join('\n')
}
