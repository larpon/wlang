// w:fmt off
{ one := 1; assert one == 1 }
{ one := 1; two := 2; assert one + two == 3 }
{ one := 1; two := one + one; assert one + two == 3 }
{ x :: 33; y :: 66; z := x + y; assert z == 99 }
{ x :: 3; y := 7; y = x; assert y == 3 }
