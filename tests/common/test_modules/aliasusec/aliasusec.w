// aliasusec imports `aliasenummod` as `em` and has a local named like the module
$import '../aliasenummod' as em

pub fn second() em.Hint {
	aliasenummod := 3
	h := em.Hint.b
	if aliasenummod == 3 {
		return h
	}
	return .a
}
