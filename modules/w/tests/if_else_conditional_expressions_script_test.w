assert (if true { 10 } else if true { 20 } else { 30 }) == 10
assert (if false { 10 } else if true { 20 } else { 30 }) == 20
assert (if false { 10 } else if false { 20 } else { 30 }) == 30
assert (if false { 10 } else if false { 20 } else if false { 30 } else { 40 }) == 40
assert (if false { 10 } else if false { 20 } else if true { 30 } else if false { 40 } else { 50 }) == 30
assert (if true { 10 } else if true { 20 } else if true { 30 } else if true { 40 } else { 50 }) == 10
assert (if 1 > 2 { 10 } else if 2 > 1 { 20 } else { 30 }) == 20
assert (if ((if false { false } else { true })) { 10 } else { 20 }) == 10
