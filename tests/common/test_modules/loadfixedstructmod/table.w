$import mem

pub c_pairs :: 4

pub struct Pair {
	a int
	b int
}

pub struct Table {
	n     int
	pairs [c_pairs]Pair
}

pub fn new_table(a mem.Allocator) &Table {
	return &Table{@allocator: a}
}
