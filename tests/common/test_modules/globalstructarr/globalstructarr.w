pub struct TaggedU64Array {
	items []u64
	tag   int
}

pub three :: TaggedU64Array{
	items: [u64(3), 4]
	tag:   1
}
