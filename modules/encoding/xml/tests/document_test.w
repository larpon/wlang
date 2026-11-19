$import mem
$import encoding.xml

fn make_manifest(a mem.Allocator) xml.Document {
	doc := xml.make_document('manifest', allocator: a)
	doc.set_attribute(doc.root, 'package', 'io.w.android')
	sdk := doc.new_element('uses-sdk')
	doc.set_attribute(sdk, 'android:minSdkVersion', '21')
	doc.root.append_child(sdk)
	application := doc.new_element('application')
	doc.root.append_child(application)
	activity := doc.new_element('activity')
	doc.set_attribute(activity, 'android:name', 'WActivity')
	application.append_child(activity)
	label := doc.new_element('label')
	label.append_child(doc.new_text('W & '))
	label.append_child(doc.new_cdata('<game>'))
	activity.append_child(label)
	doc.root.insert_child(0, doc.new_comment(' generated '))
	return doc
}

fn test_build_and_query() {
	doc := make_manifest(context.@allocator)
	defer {
		doc.free()
	}
	assert doc.root.attribute_value('package')? == 'io.w.android'
	assert doc.root.children.len == 3
	assert doc.root.children[0].kind == .comment
	sdk := doc.root.find_child('uses-sdk')?
	assert sdk.attribute_value('android:minSdkVersion')? == '21'
	if _ := doc.root.find_child('activity') {
		assert false
	}
	activity := doc.root.find_descendant('activity')?
	assert activity.attribute_value('android:name')? == 'WActivity'
	labels := doc.root.find_descendants('label', context.temp_allocator)
	assert labels.len == 1
	assert labels[0].text_content(context.temp_allocator) == 'W & <game>'
	elements := doc.root.child_elements(context.temp_allocator)
	assert elements.len == 2
	assert elements[1].is_element('application')
}

fn test_change() {
	doc := make_manifest(context.@allocator)
	defer {
		doc.free()
	}
	doc.set_attribute(doc.root, 'package', 'org.example')
	assert doc.root.attribute_value('package')? == 'org.example'
	assert doc.root.attributes.len == 1
	assert doc.remove_attribute(doc.root, 'package')
	assert !doc.remove_attribute(doc.root, 'package')
	doc.remove_child(doc.root, 0)
	assert doc.root.children[0].is_element('uses-sdk')
	sdk := doc.root.detach_child(0)
	assert doc.root.children.len == 1
	doc.root.append_child(sdk)
	assert doc.root.children[1].is_element('uses-sdk')
	assert doc.root.to_xml(pretty: false, allocator: context.temp_allocator)! == '<manifest><application><activity android:name="WActivity"><label>W &amp; <![CDATA[<game>]]></label></activity></application><uses-sdk android:minSdkVersion="21"/></manifest>'
}

fn test_to_xml() {
	doc := make_manifest(context.@allocator)
	defer {
		doc.free()
	}
	doc.nodes.insert(0, doc.new_processing_instruction('style', 'x'))
	assert doc.to_xml(allocator: context.temp_allocator)! == '<?xml version="1.0" encoding="utf-8"?>
<?style x?>
<manifest package="io.w.android">
	<!-- generated -->
	<uses-sdk android:minSdkVersion="21"/>
	<application>
		<activity android:name="WActivity">
			<label>W &amp; <![CDATA[<game>]]></label>
		</activity>
	</application>
</manifest>
'
}

fn test_arena_allocator() {
	arena := mem.make_arena(cap: 4096, grow: true)
	defer {
		arena.free()
	}
	doc := make_manifest(arena.allocator())
	assert doc.root.find_descendant('label')?.text_content(context.temp_allocator) == 'W & <game>'
	// NOTE: freeing the arena also frees the document so `doc.free()` is not needed here
}
