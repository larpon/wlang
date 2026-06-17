// w:fmt off
struct Struct {
/* BLOCK COMMENT 1 */  f1/* BLOCK COMMENT 2 */ int/* BLOCK COMMENT 3 */ // LINE COMMENT 1
  f2 string
  f3 f64 /* BLOCK COMMENT 4 */
}

// TODO: block comments (6,7,8,9 and/or 10) in receiver syntax messes with the mehod name:
// fn/* BLOCK COMMENT 5 */(/* BLOCK COMMENT 6 */s/* BLOCK COMMENT 7 */Struct/* BLOCK COMMENT 8 */)/* BLOCK COMMENT 9 */add_to_f1/* BLOCK COMMENT 10 */(/* BLOCK COMMENT 11 */i/* BLOCK COMMENT 12 */int/* BLOCK COMMENT 13 */)/* BLOCK COMMENT 14 */ {

fn/* BLOCK COMMENT 5 */(s Struct) add_to_f1(/* BLOCK COMMENT 11 */i/* BLOCK COMMENT 12 */int/* BLOCK COMMENT 13 */)/* BLOCK COMMENT 14 */ {
  s/* BLOCK COMMENT 15 */./* BLOCK COMMENT 16 */f1/* BLOCK COMMENT 17 */+=/* BLOCK COMMENT 18 */i
}

ins := Struct{}
add_to_f1_method := ins.add_to_f1
assert ins.f1 == 0
add_to_f1_method(1)
s := 5 // LINE COMMENT 2
assert ins.f1 == 1
f1 := ins.f1
add_to_f1_method(41)
assert ins.f1 == 42
add_to_f1_method_2 := ins.add_to_f1
s = 6
add_to_f1_method_2(-2)
assert ins.f1 == 40
assert f1 == 1
add_to_f1_method_2(4)
assert ins.f1 == 44
// LINE COMMENT 3
assert f1 == 1

add_to_f1_method = add_to_f1_method_2
add_to_f1_method(1)
assert ins.f1 == 45

ins.f1 = -40
add_to_f1_method(82)
assert ins.f1 == 42

println(ins)
