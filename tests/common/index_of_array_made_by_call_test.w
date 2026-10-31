struct Rec {
	id int @[primary]
	n  int
}

fn pair() []int {
	return [4, 5]
}

fn test_index_of_array_made_by_call() {
	assert pair()[1] == 5
	assert (pair())[0] + pair()[1] == 9
	hits := 0
	$for f in $typeof(Rec).fields {
		if f.attributes.len > 0 {
			assert f.attributes[0] == 'primary'
			hits++
		}
	}
	assert hits == 1
}
