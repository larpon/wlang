@[note: 'it\'s \${x}']
struct QuotedAttrs {
	n int @[label: 'a\'b']
}

fn test_type_attribute_value_with_quote() {
	attrs := $typeof(QuotedAttrs).attributes
	assert attrs.len == 1
	assert attrs[0] == 'note: it\'s \${x}'
}

fn test_field_attribute_value_with_quote() {
	s := ''
	$for f in $typeof(QuotedAttrs).fields {
		s = f.attributes[0]
	}
	assert s == 'label: a\'b'
}
