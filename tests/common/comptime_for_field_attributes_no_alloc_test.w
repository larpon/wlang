$import mem.leak

struct Tagged {
	tags []string @[omitempty; json: 'labels']
	name string
}

fn attribute_count(attributes []string) int {
	return attributes.len
}

fn test_field_attributes_passed_to_fn_do_not_allocate() {
	ld := leak.make_allocator()
	push_context {
		context.@allocator = ld.allocator()
		n := 0
		for _ in 0..3 {
			$for field in $typeof(Tagged).fields {
				n += attribute_count(field.attributes)
				for attr in field.attributes {
					n += int(attr.len)
				}
				if 'omitempty' in field.attributes {
					n++
				}
			}
		}
		assert n == 3 * (2 + 9 + 12 + 1)
	}
	assert ld.allocs == 0, ld.summary(context.temp_allocator)
}

fn test_field_attributes_view_values() {
	$for field in $typeof(Tagged).fields {
		attrs := field.attributes
		if field.name == 'tags' {
			assert attrs.len == 2
			assert attrs[0] == 'omitempty'
			assert attrs[1] == 'json: labels'
		} else {
			assert attrs.len == 0
		}
	}
}
