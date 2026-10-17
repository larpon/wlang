// w:fmt off
five_plus_ten :: fn() int { return 5 + 10 }
assert five_plus_ten() == 15

one :: fn() int { return 1 }
two :: fn() int { return 2 }
assert one() + two() == 3

a :: fn() int { return 1 }
b :: fn() int { return a() + 1 }
c :: fn() int { return b() + 1 }
assert c() == 3

five :: fn() int { return 5 }
five_by_one :: fn() int { return five() }
five_by_two :: fn() int { return five_by_one() }
assert five_by_two() == 5

fn fn_five() int { return 5 }
fn fn_five_by_one() int { return fn_five() }
fn fn_five_by_two() int { return fn_five_by_one() }
assert fn_five_by_two() == 5

returns_one :: fn() int { return 1 }
returns_one_returner :: fn() fn() int { return returns_one }
assert returns_one_returner()() == 1

returns_one_semi :: fn() int { return 1; }
returns_one_semi_returner :: fn() fn() int { return returns_one_semi; }
assert returns_one_semi_returner()() == 1
