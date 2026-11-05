struct Node.<$T> {
	v    $T
	next &Node.<$T>
}

fn test_poly_type_recursive() {
	tail :: &Node.<int>{v: 2, next: nil}
	head :: Node.<int>{v: 1, next: tail}
	assert head.v == 1
	assert head.next.v == 2
	assert head.next.next == nil
}
