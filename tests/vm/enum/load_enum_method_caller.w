$load './testloadenummod.w'

e :: make_east()
assert e.is_horizontal()
n :: make_north()
assert !n.is_horizontal()
