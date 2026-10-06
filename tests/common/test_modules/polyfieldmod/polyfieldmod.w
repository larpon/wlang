$import '../polybox' as polybox

pub struct Mailbox {
	c   chan int
	box polybox.Box.<int>
}

pub fn new_mailbox() &Mailbox {
	return &Mailbox{
		c:   chan int{cap: 2}
		box: polybox.Box.<int>{
			v: 7
		}
	}
}
