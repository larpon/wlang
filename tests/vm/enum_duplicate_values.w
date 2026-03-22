enum AllowDupes {
  zero
  one
  two
  three
  four
  three_dup = three
  four_dup = 4
}

assert AllowDupes.three == .three_dup
assert AllowDupes.four == .four_dup
