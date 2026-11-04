$load './testloadenummod.w'

n :: Direction.north
assert n == .north
assert !directions_equal(n, .east)
