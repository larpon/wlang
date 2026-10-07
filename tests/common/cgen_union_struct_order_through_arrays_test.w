// Testing struct cycle through array fields (`BExpr` -> `[]BAnd` -> `[]BUnary` -> `BUnaryData` -> `BExpr`)
struct BExpr {
	expr BOr
}

struct BOr {
	exprs []BAnd
}

struct BAnd {
	exprs []BUnary
}

union BUnaryData {
	not  BNot
	expr BExpr
	num  int
}

struct BUnary {
	data BUnaryData
}

struct BNot {
	expr &BUnary
}

fn test_union_struct_order_through_arrays() {
	u := BUnary{
		data: BUnaryData{
			num: 3
		}
	}
	assert u.data.num == 3
}
