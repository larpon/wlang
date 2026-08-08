// w:fmt off
struct S {
x int
// TODO: y int = 2
}
union U {
a int
b f64
// dangling
// two lines
}
enum E {
red
green
// blue
}
struct OnlyComment {
// nothing yet
}
struct Trailing {
x int
// last
} // after brace
struct Spaced {
x int

// spaced
}
