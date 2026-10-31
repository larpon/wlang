$import './test_modules/containermethodmod' as containermethodmod

fn (words []string) describe() string {
	return 'program ${words.len}'
}

fn test_program_and_module_container_methods() {
	assert 'a b'.split(' ').describe() == 'program 2'
	assert containermethodmod.describe_split('a b c') == 3
}
