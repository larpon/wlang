// fixedmodenummod has a fixed array const of an enum from a module the importing program does not import
$import '../aliasenummod' as aliasenummod

pub c_hints :[2]aliasenummod.Hint: [aliasenummod.Hint.a, .b]

pub fn second() int {
	return int(c_hints[1])
}
