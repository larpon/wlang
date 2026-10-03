struct Tag {
	id int
}

fn pick(t Tag) string {
	return match t {
		Tag{id: 1} { 'one' }
		Tag{id: 2} { 'two' }
		else { 'many' }
	}
}

fn test_struct_match_branches() {
	assert pick(Tag{id: 1}) == 'one'
	assert pick(Tag{id: 2}) == 'two'
	assert pick(Tag{id: 7}) == 'many'
	println('${pick(Tag{id: 1})} ${pick(Tag{id: 2})} ${pick(Tag{id: 7})}')
}
