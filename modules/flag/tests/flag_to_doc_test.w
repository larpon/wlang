// Ported from V's `vlib/flag/flag_to_doc_test.v`
$import flag

@[xdoc: 'Some config struct'; footer: 'Use ESC to exit'; name: 'an app'; version: '1.2.3']
struct Config {
	show_version bool @[short: v; xdoc: 'Show version and exit']
	debug_level  int @[long: debug; short: d; xdoc: 'Debug level']
	level        f32 @[only: l; xdoc: 'This doc text is overwritten']
}

@[name: 'flag_to_doc_test'; version: '1.0']
struct DocTest {
	show_version bool @[short: v; xdoc: 'Show version and exit']
	debug_level  int @[long: debug; short: d; xdoc: 'Debug level']
	level        f32 @[only: l; xdoc: 'Override this doc string']
	example      string
	square       bool
	multi        int @[only: m; repeats]
	wroom        []int @[short: w]
	the_limit    string
}

fn doc1() string {
	lines := [
		'an app 1.2.3',
		'--------------------------------------------------------',
		'Some config struct',
		'',
		'Options:',
		'  -v, --show-version        Show version and exit',
		'',
		'  -d, --debug <int>         Debug level',
		'',
		'  -l <f32>                  This doc text is overwritten',
		'Use ESC to exit',
	]
	return lines.join('\n')
}

fn doc2() string {
	lines := [
		'an app 1.2.3',
		'-----------------------------------------------------------------------------',
		'Some config struct',
		'',
		'Options:',
		'  -v, --show-version        Show version and exit',
		'',
		'  -d, --debug <int>         Debug level',
		'',
		'  -l <f32>                  This is a doc string of the field `level` on',
		'                            struct `Config`',
		'',
		'  -e, --extra               Extra flag that does not exist on the struct, but',
		'                            we want documented (in same format as the others)',
		'Use ESC to exit',
	]
	return lines.join('\n')
}

fn doc3() string {
	lines := [
		'my app 1.0',
		'--------------------------------------------------------',
		'My application',
		'',
		'Options:',
		'  -v, --show-version        Show version and exit',
		'',
		'  -d, --debug <int>         Debug level',
		'',
		'  -l <f32>                  This doc text is overwritten',
		'Use ESC to exit',
	]
	return lines.join('\n')
}

fn doc4() string {
	lines := [
		'flag_to_doc_test 1.0',
		'--------------------------------------------------------------------------------',
		'Flag to doc test.',
		'Content here',
		'',
		'Options:',
		'  -v, --show-version        Show version and exit',
		'',
		'  -d, --debug <int>         Debug level',
		'',
		'  -l <f32>                  Level of lorem ipsum',
		'                            and more',
		'                            many many many more.',
		'                            Notice how user newlines/format is kept since',
		'                            input lines are all less or within',
		'                            the default layout.description_padding',
		'                            and max width',
		'',
		'  --example <string>        Looong example text without newlines or anything',
		'                            else and lorem ipsum and more and many many many',
		'                            more. Should be auto fitted',
		'',
		'  --square',
		'',
		'  -m, -mmm... (can repeat)  This flag can be repeated',
		'',
		'  -w, --wroom <int> (allowed multiple times)',
		'',
		'  --the-limit <string>      Looongbobbytextwithoutnewlinesoranythingelseandlorem',
		'                            ipsumandmoreandmanymanymanymore',
		'                            ffffffffffffffffffffffffffffffff f',
		'',
		'  -e, --extra               Secret flag that does not exist on the struct,',
		'                            but we want documented (in same format as the',
		'                            others)',
		'',
		'  -q, --quiet-and-quite-long-flag <string>',
		'                            Mega long description and secret flag that does',
		'                            not exist on the struct, but we want documented.',
		'                            Also the flag has custom newlines and the flag',
		'                            line itself is super long',
		'',
		'Footer content',
	]
	return lines.join('\n')
}

fn doc5() string {
	lines := [
		'flag_to_doc_test 1.0',
		'--------------------------------------------------------------------------------',
		'Flag to doc test.',
		'Content here',
		'',
		'Options:',
		'  -v, --show-version        Show version and exit',
		'  -d, --debug <int>         Debug level',
		'  -l <f32>                  Level of lorem ipsum',
		'                            and more',
		'                            many many many more.',
		'                            Notice how user newlines/format is kept since',
		'                            input lines are all less or within',
		'                            the default layout.description_padding',
		'                            and max width',
		'  --example <string>        Looong example text without newlines or anything',
		'                            else and lorem ipsum and more and many many many',
		'                            more. Should be auto fitted',
		'  --square',
		'  -m, -mmm... (can repeat)  This flag can be repeated',
		'  -w, --wroom <int> (allowed multiple times)',
		'  --the-limit <string>      Looongbobbytextwithoutnewlinesoranythingelseandlorem',
		'                            ipsumandmoreandmanymanymanymore',
		'                            ffffffffffffffffffffffffffffffff f',
		'  -e, --extra               Secret flag that does not exist on the struct,',
		'                            but we want documented (in same format as the',
		'                            others)',
		'  -q, --quiet-and-quite-long-flag <string>',
		'                            Mega long description and secret flag that does',
		'                            not exist on the struct, but we want documented.',
		'                            Also the flag has custom newlines and the flag',
		'                            line itself is super long',
		'',
		'Footer content',
	]
	return lines.join('\n')
}

fn field_docs() #[string]string {
	return #{
		'level': 'Level of lorem ipsum\nand more\nmany many many more.\nNotice how user newlines/format is kept since\ninput lines are all less or within\nthe default layout.description_padding\nand max width'
		'example': 'Looong example text without newlines or anything else and lorem ipsum and more and many many many more. Should be auto fitted'
		'the_limit': 'Looongbobbytextwithoutnewlinesoranythingelseandlorem ipsumandmoreandmanymanymanymore ffffffffffffffffffffffffffffffff f'
		'multi': 'This flag can be repeated'
		'-e, --extra': 'Secret flag that does not exist on the struct, but we want documented (in same format as the others)'
		'-q, --quiet-and-quite-long-flag <string>': 'Mega long description and secret flag that does not exist on the struct, but we want documented. Also the flag has custom newlines\nand the flag line itself is super long'
	}
}

fn test_direct_to_doc() ! {
	// NOTE: bound to a local since `call()! == call()` breaks the C backend (docs/KNOWN_BUGS.md)
	d1 := flag.to_doc(Config{})!
	assert d1 == doc1()
}

fn test_attrs() ! {
	d2 := flag.to_doc(Config{},
		fields: #{
			'level': 'This is a doc string of the field `level` on struct `Config`'
			'-e, --extra': 'Extra flag that does not exist on the struct, but we want documented (in same format as the others)'
		}
	)!
	assert d2 == doc2()
}

fn test_attrs_override() ! {
	d3 := flag.to_doc(Config{},
		name:        'my app'
		version:     '1.0'
		description: 'My application'
	)!
	assert d3 == doc3()
}

fn test_flag_to_doc_spacing_and_new_lines() ! {
	d4 := flag.to_doc(DocTest{},
		description: 'Flag to doc test.\nContent here'
		footer:      '\nFooter content'
		fields:      field_docs()
	)!
	assert d4 == doc4()

	// Test in compact mode also
	d5 := flag.to_doc(DocTest{},
		options:     flag.DocOptions{
			compact: true
		}
		description: 'Flag to doc test.\nContent here'
		footer:      '\nFooter content'
		fields:      field_docs()
	)!
	assert d5 == doc5()
}

fn main() {
	test_direct_to_doc() or { panic(err.msg()) }
	test_attrs() or { panic(err.msg()) }
	test_attrs_override() or { panic(err.msg()) }
	test_flag_to_doc_spacing_and_new_lines() or { panic(err.msg()) }
}
