enum Op {
	aa
	bb
}

b := Op.aa
s := match b {
	.aa { yes }
	else { other }
}

println(s)
println(yes.str()) // member access on an undefined ident
x := yes
println(x.str()) // member access on something coming from an undefined ident
