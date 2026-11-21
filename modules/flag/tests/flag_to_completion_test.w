$import flag
$import complete

enum Target {
	linux
	windows
}

@[name: 'app'; xdoc: 'An app']
struct Options {
	verbose bool @[short: v; xdoc: 'Verbose output']
	target  Target @[xdoc: 'Target OS']
	output  string @[short: o; complete: files]
	shader  []string @[complete: '*.glsl|*.wgsl']
	level   int @[only: l; repeats]
	config  string @[complete: 'debug|release']
	skipped int @[ignore]
	inputs  []string @[tail; complete: '*.w']
}

fn complete_words(command &complete.Command, words []string) string {
	request := ['--']
	for word in words {
		request << word
	}
	return command.complete(request) or { panic(err.msg()) }
}

fn test_to_completion() {
	app_completion := flag.to_completion(Options{})!
	assert app_completion.name == 'app'
	assert app_completion.help == 'An app'
	assert app_completion.flags.len == 6
	assert app_completion.flags[0] == complete.Flag{
		name:  '--verbose'
		short: '-v'
		help:  'Verbose output'
	}
	assert app_completion.flags[1].name == '--target'
	assert app_completion.flags[1].has_arg
	assert app_completion.flags[1].arg.words == ['linux', 'windows']
	assert app_completion.flags[2].short == '-o'
	assert app_completion.flags[2].arg.files
	assert app_completion.flags[3].arg.extensions == ['.glsl', '.wgsl']
	assert app_completion.flags[4] == complete.Flag{
		name: '-l'
	}
	assert app_completion.flags[5].arg.words == ['debug', 'release']
	assert app_completion.args.extensions == ['.w']
}

fn test_to_completion_completes() {
	app_completion := flag.to_completion(Options{}, name: 'other')!
	assert app_completion.name == 'other'
	assert complete_words(&app_completion, ['other', '--t']) == '--target\tTarget OS\n:none'
	assert complete_words(&app_completion, ['other', '--target=w']) == '--target=windows\n:none'
	assert complete_words(&app_completion, ['other', '--config', '']) == 'debug\nrelease\n:none'
	assert complete_words(&app_completion, ['other', '-o', '']) == ':files'
	assert complete_words(&app_completion, ['other', '-v', '']) == ':files .w'
}

fn test_to_completion_w_style() {
	app_completion := flag.to_completion(Options{}, style: .w)!
	assert app_completion.flags[0].name == '-verbose'
	assert complete_words(&app_completion, ['app', '-target', '']) == 'linux\nwindows\n:none'
}

fn lookup_targets(query complete.Query) []complete.Candidate {
	return [complete.Candidate{word: 'freebsd'}]
}

fn test_to_completion_lookups() {
	lookups := #[string]complete.LookupFn{}
	lookups['target'] = lookup_targets
	lookups['inputs'] = lookup_targets
	app_completion := flag.to_completion(Options{}, lookups: lookups)!
	assert complete_words(&app_completion, ['app', '--target', '']) == 'linux\nwindows\nfreebsd\n:none'
	assert complete_words(&app_completion, ['app', 'f']) == 'freebsd\n:files .w'
}
