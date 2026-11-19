$import os
$import strings
$import encoding.xml

c_testdata_dir :: '${@w.modules}/encoding/xml/tests/testdata'

fn parse_error(text string) string {
	doc := xml.parse(text) or { return err.msg() }
	doc.free()
	return ''
}

fn events(text string) string {
	r := xml.new_reader(text) or { return err.msg() }
	defer {
		r.free()
	}
	sb := strings.new_builder(64, context.temp_allocator)
	for {
		event := r.next() or { return err.msg() }
		match event.kind {
			.start_element {
				sb.write_string('<${event.name}'@temp)
				if event.namespace.len > 0 {
					sb.write_string(' {${event.namespace}}'@temp)
				}
				for attribute in event.attributes {
					sb.write_string(' ${attribute.name}=${attribute.value}'@temp)
				}
				sb.write_byte(`>`)
			}
			.end_element {
				sb.write_string('</${event.name}>'@temp)
			}
			.text {
				sb.write_string('"${event.text}"'@temp)
			}
			.end_document {
				break
			}
			else {
				sb.write_string('${event.kind}(${event.name},${event.text})'@temp)
			}
		}
	}
	return sb.str_view()
}

fn next_error(r &xml.Reader) string {
	event := r.next() or { return err.msg() }
	return '${event.kind}'
}

fn test_android_manifest() {
	doc := xml.parse_file(os.join_path(c_testdata_dir, 'example_AndroidManifest.xml', context.temp_allocator))!
	defer {
		doc.free()
	}
	root := doc.root
	assert root.name == 'manifest'
	assert root.attributes.len == 6
	assert root.attributes[0].name == 'xmlns:tools'
	assert root.attributes[5].name == 'package'
	assert root.attribute_value('xmlns:android')? == 'http://schemas.android.com/apk/res/android'
	assert root.attribute_value('package')? == 'io.v.android'
	if _ := root.attribute_value('android:package') {
		assert false
	}
	sdk := root.find_child('uses-sdk')?
	assert sdk.attribute_value('android:minSdkVersion')? == '21'
	assert sdk.attribute_value_ns('http://schemas.android.com/apk/res/android', 'minSdkVersion')? == '21'
	app := root.find_child_ns('', 'application')?
	assert app.attribute_value('tools:replace')? == 'android:icon,android:theme,android:allowBackup,label'
	activity := app.find_child('activity')?
	assert activity.attribute_value('android:name')? == 'io.v.android.VActivity'
	filter := activity.find_child('intent-filter')?
	assert filter.child_elements(context.temp_allocator).len == 2
	action := filter.find_child('action')?
	assert action.attribute_value('android:name')? == 'android.intent.action.MAIN'
	if _ := root.find_child('activity') {
		assert false
	}
}

fn test_android_manifest_with_comments() {
	doc := xml.parse_file(os.join_path(c_testdata_dir, 'example_sdl_AndroidManifest.xml', context.temp_allocator))!
	defer {
		doc.free()
	}
	features := doc.root.find_children('uses-feature', context.@allocator)
	defer {
		features.free()
	}
	assert features.len == 6
	assert features[1].attribute_value('android:name')? == 'android.hardware.touchscreen'
	permissions := doc.root.find_children('uses-permission', context.temp_allocator)
	assert permissions.len == 1
	assert permissions[0].attribute_value('android:name')? == 'android.permission.VIBRATE'
	activity := doc.root.find_child('application')?.find_child('activity')?
	assert activity.find_children('intent-filter', context.temp_allocator).len == 2
	// comments are kept and written back
	text := doc.to_xml(allocator: context.temp_allocator)!
	again := xml.parse(text)!
	assert again.to_xml(allocator: context.temp_allocator)! == text
	again.free()
}

fn test_events() {
	assert events('<?xml version="1.0"?>\n<!-- c --><a x="1">t<b/><?pi d?><![CDATA[c]]></a>\n<!-- end -->\n') == '.comment(, c )<a x=1>"t"<b></b>.processing_instruction(pi,d).cdata(,c)</a>.comment(, end )'
	assert events('<a>x &amp; y</a>') == '<a>"x & y"</a>'
}

fn test_text_and_entities() {
	doc := xml.parse('<?xml version="1.0"?>\n<!-- c --><a x="1 &lt; 2 &amp;&#65;&#x42;&#xe6;&#x1F600;" y=\'"\'>x &gt; y&quot;&apos;<!-- c -->z<?pi x?>&#8364;</a>\n<!-- end -->\n', skip_comments: true)!
	defer {
		doc.free()
	}
	assert doc.root.attribute_value('x')? == '1 < 2 &ABæ😀'
	assert doc.root.attribute_value('y')? == '"'
	assert doc.root.children.len == 3
	assert doc.root.children[0].text == 'x > y"\'z'
	assert doc.root.children[1].kind == .processing_instruction
	assert doc.root.children[2].text == '€'
	assert doc.nodes.len == 1
	assert doc.version == '1.0'
}

fn test_cdata() {
	doc := xml.parse('<a><![CDATA[<b>&amp;]]>!<![CDATA[]]></a>')!
	defer {
		doc.free()
	}
	assert doc.root.children.len == 3
	assert doc.root.children[0].kind == .cdata
	assert doc.root.children[0].text == '<b>&amp;'
	assert doc.root.text_content(context.temp_allocator) == '<b>&amp;!'
}

fn test_whitespace_and_line_ends() {
	doc := xml.parse('<a>\r\n <b> x\ry </b>\n</a>')!
	assert doc.root.children.len == 1
	assert doc.root.children[0].children[0].text == ' x\ny '
	doc.free()
	kept := xml.parse('<a x="1\r\n2\t3">\r\n <b/>\n</a>', keep_whitespace: true)!
	assert kept.root.attribute_value('x')? == '1 2 3'
	assert kept.root.children.len == 3
	assert kept.root.children[0].text == '\n '
	// kept whitespace is written back unchanged
	assert kept.root.to_xml(allocator: context.temp_allocator)! == '<a x="1 2 3">\n <b/>\n</a>\n'
	kept.free()
}

fn test_doctype_entities() {
	text := '<?xml version="1.0" standalone="yes"?>
<!DOCTYPE doc [
<!ENTITY greeting "hello &name;">
<!ENTITY name "<b>world</b>">
<!ENTITY amp2 "&#38;#38;">
<!ENTITY % decls "<!ENTITY from-pe \'pe text\'>">
%decls;
<!ELEMENT doc (#PCDATA | b)*>
<!ATTLIST doc version CDATA #FIXED "1" kind NMTOKENS "a  b" id ID #IMPLIED>
<!NOTATION png PUBLIC "image/png">
]>
<doc id="  x  " a="&amp2;&name;">&greeting;! &from-pe; &amp2;</doc>'
	assert parse_error(text) == 'xml: `<` in value of entity `name` at line 12, column 26'
	doc := xml.parse(text.replace(' a="&amp2;&name;"', '', context.temp_allocator))!
	defer {
		doc.free()
	}
	assert doc.standalone == .yes
	assert doc.nodes.len == 2
	assert doc.nodes[0].kind == .doctype
	assert doc.nodes[0].name == 'doc'
	assert doc.nodes[0].text.starts_with('[\n<!ENTITY greeting')
	assert doc.root.attribute_value('version')? == '1'
	assert doc.root.attribute_value('kind')? == 'a b'
	assert doc.root.attribute_value('id')? == 'x'
	assert doc.root.text_content(context.temp_allocator) == 'hello world! pe text &'
	assert doc.root.find_child('b')?.text_content(context.temp_allocator) == 'world'
	// the doctype is written back
	assert doc.to_xml(pretty: false, allocator: context.temp_allocator)!.contains('<!DOCTYPE doc [\n<!ENTITY greeting')
}

fn test_entity_errors() {
	assert parse_error('<a>&b;</a>') == 'xml: undeclared entity `b` at line 1, column 4'
	assert parse_error('<!DOCTYPE a [<!ENTITY e "&e;">]><a>&e;</a>') == 'xml: recursive entity `e` in entity `e` at line 1, column 39'
	assert parse_error('<!DOCTYPE a [<!ENTITY e "<b>">]><a>&e;</b></a>') == 'xml: element `b` has no close tag in entity `e` at line 1, column 39'
	assert parse_error('<!DOCTYPE a [<!ENTITY e SYSTEM "e.xml">]><a>&e;</a>') == 'xml: external entity `e` is not loaded at line 1, column 45'
	// a reference to an entity declared in an external subset that is not read is left out
	doc := xml.parse('<!DOCTYPE a SYSTEM "a.dtd"><a>x&e;y</a>')!
	assert doc.root.text_content(context.temp_allocator) == 'xy'
	assert doc.system_id == 'a.dtd'
	doc.free()
	laughs := strings.new_builder(1024, context.temp_allocator)
	laughs.write_string('<!DOCTYPE a [<!ENTITY l0 "lol">')
	for i in 1..10 {
		laughs.write_string('<!ENTITY l${i} "${'&l${i - 1};'.repeat(10, context.temp_allocator)}">'@temp)
	}
	laughs.write_string(']><a>&l9;</a>')
	laughs_doc := xml.parse(laughs.str_view(), max_expansion: 100000) or {
		assert err.msg().starts_with('xml: entities expand to more than 100000 bytes')
		return
	}
	laughs_doc.free()
	assert false
}

fn test_namespaces() {
	text := '<a xmlns="urn:a" xmlns:p="urn:p"><p:b p:x="1" y="2"><c xmlns=""/></p:b></a>'
	assert events(text) == '<a {urn:a} xmlns=urn:a xmlns:p=urn:p><p:b {urn:p} p:x=1 y=2><c xmlns=></c></p:b></a>'
	doc := xml.parse(text)!
	defer {
		doc.free()
	}
	b := doc.root.find_child_ns('urn:p', 'b')?
	assert b.attribute_value_ns('urn:p', 'x')? == '1'
	assert b.attribute_value_ns('', 'y')? == '2'
	assert b.children[0].namespace == ''
	assert doc.root.attributes[1].namespace == 'http://www.w3.org/2000/xmlns/'
	assert parse_error('<p:a/>') == 'xml: undeclared namespace prefix `p` at line 1, column 1'
	assert parse_error('<a xmlns:p="urn:p" xmlns:q="urn:p" p:x="1" q:x="2"/>') == 'xml: duplicate attribute `q:x` at line 1, column 1'
	assert parse_error('<a xmlns:p=""/>') == 'xml: empty namespace URI of prefix `p` at line 1, column 1'
	// without namespaces, names are only checked as names
	plain := xml.parse('<p:a q:x="1"/>', namespaces: false)!
	assert plain.root.attribute_value('q:x')? == '1'
	plain.free()
}

fn test_encodings() {
	utf16 := [u8(0xFF), 0xFE, `<`, 0, `a`, 0, `>`, 0, 0xE6, 0, 0x3D, 0xD8, 0x00, 0xDE, `<`, 0, `/`, 0, `a`, 0, `>`, 0]
	doc := xml.parse(string{
		str: utf16.data
		len: u32(utf16.len)
	})!
	assert doc.root.text_content(context.temp_allocator) == 'æ😀'
	doc.free()
	// w:fmt off
	latin1 := [
		u8(`<`), `?`, `x`, `m`, `l`, ` `, `v`, `e`, `r`, `s`, `i`, `o`, `n`, `=`, `"`, `1`, `.`, `0`, `"`, ` `,
		`e`, `n`, `c`, `o`, `d`, `i`, `n`, `g`, `=`, `"`, `l`, `a`, `t`, `i`, `n`, `1`, `"`, `?`, `>`, `<`, `a`, `>`, 0xE6,
		`<`, `/`, `a`, `>`,
	]
	// w:fmt on
	doc2 := xml.parse(string{
		str: latin1.data
		len: u32(latin1.len)
	})!
	assert doc2.root.text_content(context.temp_allocator) == 'æ'
	assert doc2.encoding == 'latin1'
	doc2.free()
	doc3 := xml.parse('\xEF\xBB\xBF<a>x</a>')!
	assert doc3.root.text_content(context.temp_allocator) == 'x'
	doc3.free()
	assert parse_error('<?xml version="1.0" encoding="koi8-r"?><a/>') == 'xml: encoding `koi8-r` is not supported or does not match the text'
	assert parse_error('<a>\xFF</a>') == 'xml: invalid UTF-8 at line 1, column 4'
	assert parse_error('<a>\x01</a>') == 'xml: character 1 is not allowed at line 1, column 4'
}

fn test_errors() {
	assert parse_error('') == 'xml: expected root element at line 1, column 1'
	assert parse_error('<a>') == 'xml: element `a` has no close tag at line 1, column 4'
	assert parse_error('<a></b>') == 'xml: close tag `b` does not match `a` at line 1, column 6'
	assert parse_error('<a/><b/>') == 'xml: element after root element at line 1, column 5'
	assert parse_error('<a/>x') == 'xml: text after root element at line 1, column 5'
	assert parse_error('<a/></a>') == 'xml: close tag outside root element at line 1, column 5'
	assert parse_error('<a x="1" x="2"/>') == 'xml: duplicate attribute `x` at line 1, column 10'
	assert parse_error('<a x="<"/>') == 'xml: `<` in attribute value at line 1, column 7'
	assert parse_error('<a>]]></a>') == 'xml: `]]>` in text at line 1, column 4'
	assert parse_error('<a><!-- a -- b --></a>') == 'xml: `--` in comment at line 1, column 11'
	assert parse_error('<a>&#0;</a>') == 'xml: invalid character reference at line 1, column 4'
	assert parse_error('<a>&#xD800;</a>') == 'xml: invalid character reference at line 1, column 4'
	assert parse_error('<a/><?xml version="1.0"?>') == 'xml: XML declaration is not at the start or target `xml` is reserved at line 1, column 5'
	assert parse_error('<?xml version="2.0"?><a/>') == 'xml: unsupported XML version at line 1, column 20'
	assert parse_error('<a\n  b="1"c="2"/>') == 'xml: expected whitespace, `>` or `/>` at line 2, column 8'
	assert parse_error('<a>\n  <b>\n</a>') == 'xml: close tag `a` does not match `b` at line 3, column 3'
	assert parse_error('<a><b><c/></b></a>'.replace('<c/>', '<c><c/></c>', context.temp_allocator)) == ''
	deep := '<a>'.repeat(20, context.temp_allocator)
	r := xml.new_reader(deep, max_depth: 10)!
	for _ in 0..10 {
		r.next()!
	}
	assert next_error(r) == 'xml: elements nested too deep at line 1, column 34'
	r.free()
}

fn test_mixed_content_written_back() {
	text := '<a><b/>y<c>z</c></a>'
	doc := xml.parse(text)!
	defer {
		doc.free()
	}
	assert doc.root.to_xml(allocator: context.temp_allocator)! == '${text}\n'
}
