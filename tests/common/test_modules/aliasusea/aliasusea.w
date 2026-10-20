$import '../aliasenummod' as aliasenummod

pub fn pick() aliasenummod.Hint {
	h := aliasenummod.Hint.a
	h = .b
	return h
}
