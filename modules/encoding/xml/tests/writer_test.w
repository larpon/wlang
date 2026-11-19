$import encoding.xml

fn write_manifest(pretty bool) !string {
	w := xml.make_writer(pretty: pretty)
	defer {
		w.free()
	}
	w.declaration()!
	w.start_element('manifest')!
	w.attribute('xmlns:android', 'http://schemas.android.com/apk/res/android')!
	w.attribute('package', 'io.v.android')!
	w.comment(' OpenGL ES 2.0 ')!
	w.start_element('uses-feature')!
	w.attribute('android:glEsVersion', '0x00020000')!
	w.end_element()!
	w.start_element('application')!
	w.attribute('android:label', 'V & W')!
	w.start_element('activity')!
	w.attribute('android:name', 'io.v.android.VActivity')!
	w.end_element()!
	w.end_element()!
	w.end_element()!
	return w.to_string(context.@allocator)!
}

fn test_pretty() {
	text := write_manifest(true)!
	assert text == '<?xml version="1.0" encoding="utf-8"?>
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="io.v.android">
	<!-- OpenGL ES 2.0 -->
	<uses-feature android:glEsVersion="0x00020000"/>
	<application android:label="V &amp; W">
		<activity android:name="io.v.android.VActivity"/>
	</application>
</manifest>
'
	context.@allocator.free(text.str)
}

fn test_compact() {
	text := write_manifest(false)!
	assert text == '<?xml version="1.0" encoding="utf-8"?><manifest xmlns:android="http://schemas.android.com/apk/res/android" package="io.v.android"><!-- OpenGL ES 2.0 --><uses-feature android:glEsVersion="0x00020000"/><application android:label="V &amp; W"><activity android:name="io.v.android.VActivity"/></application></manifest>'
	context.@allocator.free(text.str)
}

fn test_escaping() {
	w := xml.make_writer(pretty: false)
	w.start_element('a')!
	w.attribute('x', '<"a" & \'b\'>\n\t\r')!
	w.text('<"a" & \'b\'>\n\t\r]]>')!
	w.end_element()!
	text := w.to_string(context.temp_allocator)!
	w.free()
	assert text == '<a x="&lt;&quot;a&quot; &amp; \'b\'&gt;&#10;&#9;&#13;">&lt;"a" &amp; \'b\'&gt;\n\t&#13;]]&gt;</a>'
}

fn test_text_is_not_indented() {
	w := xml.make_writer()
	w.start_element('a')!
	w.start_element('b')!
	w.text('x')!
	w.start_element('c')!
	w.end_element()!
	w.end_element()!
	w.end_element()!
	text := w.to_string(context.temp_allocator)!
	w.free()
	assert text == '<a>\n\t<b>x<c/></b>\n</a>\n'
}

fn test_cdata_comment_processing_instruction_doctype() {
	w := xml.make_writer(indent: '  ')
	w.declaration(standalone: .yes)!
	w.doctype('a', 'SYSTEM "a.dtd"')!
	w.processing_instruction('style', 'href="a.css"')!
	w.start_element('a')!
	w.start_element('b')!
	w.cdata('x]]>y')!
	w.end_element()!
	w.processing_instruction('empty', '')!
	w.end_element()!
	text := w.to_string(context.temp_allocator)!
	w.free()
	assert text == '<?xml version="1.0" encoding="utf-8" standalone="yes"?>
<!DOCTYPE a SYSTEM "a.dtd">
<?style href="a.css"?>
<a>
  <b><![CDATA[x]]]]><![CDATA[>y]]></b>
  <?empty?>
</a>
'
}

fn test_is_valid_name() {
	assert xml.is_valid_name('a')
	assert xml.is_valid_name('android:name')
	assert xml.is_valid_name('_x-1.2')
	assert xml.is_valid_name('æøå')
	assert !xml.is_valid_name('')
	assert !xml.is_valid_name('1a')
	assert !xml.is_valid_name('-a')
	assert !xml.is_valid_name('a b')
	assert !xml.is_valid_name('a"')
	assert xml.local_name('android:name') == 'name'
	assert xml.local_name('name') == 'name'
	assert xml.prefix('android:name') == 'android'
	assert xml.prefix('name') == ''
}

fn test_errors_leave_writer_unchanged() {
	w := xml.make_writer(pretty: false)
	defer {
		w.free()
	}
	w.start_element('1a') or {
		assert err.msg() == 'xml: invalid element name `1a`'
	}
	w.end_element() or {
		assert err.msg() == 'xml: no element to end'
	}
	w.text('x') or {
		assert err.msg() == 'xml: text is not in an element'
	}
	w.start_element('a')!
	w.attribute('x', '1')!
	w.attribute('x', '2') or {
		assert err.msg() == 'xml: duplicate attribute `x`'
	}
	w.attribute('y', 'a\x01') or {
		assert err.msg() == 'xml: invalid character 1 in attribute value'
	}
	w.comment('a--b') or {
		assert err.msg() == 'xml: comment `a--b` contains `--` or ends with `-`'
	}
	w.processing_instruction('xml', '') or {
		assert err.msg() == 'xml: invalid processing instruction target `xml`'
	}
	w.doctype('a', '') or {
		assert err.msg() == 'xml: doctype must be before the root element'
	}
	w.declaration() or {
		assert err.msg() == 'xml: XML declaration must be first'
	}
	w.to_string(context.temp_allocator) or {
		assert err.msg() == 'xml: element `a` has no close tag'
	}

	// the open tag is still open after the errors
	w.attribute('y', '2')!
	w.text('t')!
	w.end_element()!
	w.attribute('z', '3') or {
		assert err.msg() == 'xml: attribute `z` is not in an open tag'
	}
	assert w.to_string(context.temp_allocator)! == '<a x="1" y="2">t</a>'
}

fn test_write_node_checks_all_nodes_first() {
	doc := xml.make_document('a')
	defer {
		doc.free()
	}
	b := doc.new_element('b')
	b.append_child(doc.new_comment('bad--comment'))
	doc.root.append_child(doc.new_text('x'))
	doc.root.append_child(b)
	w := xml.make_writer(pretty: false)
	defer {
		w.free()
	}
	w.start_element('r')!
	w.write_node(doc.root) or {
		assert err.msg() == 'xml: comment `bad--comment` contains `--` or ends with `-`'
	}
	w.end_element()!
	assert w.to_string(context.temp_allocator)! == '<r/>'
	text := doc.to_xml() or {
		assert err.msg() == 'xml: comment `bad--comment` contains `--` or ends with `-`'
		return
	}
	assert text == ''
}
