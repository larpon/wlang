struct Inner {
	body []int
	n    int
}

struct Outer {
	inner Inner
}

fn test_assign_to_the_receiver_field() {
	i := Inner{
		body: [1, 2, 3]
	}
	old :: i.body.data
	i.body = i.body.clone()
	assert i.body.data != old
	assert i.body == [1, 2, 3]
}

fn test_assign_to_a_nested_receiver_field() {
	o := Outer{
		inner: Inner{
			body: [1, 2, 3]
		}
	}
	old :: o.inner.body.data
	o.inner.body = o.inner.body.clone()
	assert o.inner.body.data != old
}

fn test_assign_to_an_element_of_the_receiver() {
	i := Inner{
		body: [1, 2, 3]
	}
	i.body[0] = i.body.pop()
	assert i.body == [3, 2]
}

fn test_assign_to_a_sibling_of_the_receiver() {
	i := Inner{
		body: [1, 2, 3]
	}
	i.n = i.body.pop()
	assert i.n == 3
	assert i.body == [1, 2]
}
