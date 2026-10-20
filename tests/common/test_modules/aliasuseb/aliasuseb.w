// aliasuseb imports `aliasenummod` as `em` and declares a fn named like the module
$import '../aliasenummod' as em

pub fn aliasenummod() int {
	return 7
}

pub fn first() em.Hint {
	return .a
}

pub fn pt_sum() int {
	p := em.Pt{}
	q :em.Pt: em.Pt{
		x: 2
	}
	return aliasenummod() + p.x + q.x
}

pub fn boxed() int {
	b := em.Box.<int>{
		v: 5
	}
	c :em.Box.<int>: em.Box.<int>{
		v: 6
	}
	return b.v + c.v
}
