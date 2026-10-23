fn sum_until_closed(ch chan int) int {
	total := 0
	for {
		i := <-ch or { -1 }
		if i < 0 {
			break
		}
		total += i
	}
	return total
}

fn first_or_zero(ch chan int) int {
	if i := <-ch {
		return i
	}
	return 0
}

pub fn sum(values []int) int {
	ch := chan int{cap: values.len}
	for _, v in values {
		ch <- v
	}
	ch.close()
	return sum_until_closed(ch)
}

pub fn first(values []int) int {
	ch := chan int{cap: values.len + 1}
	for _, v in values {
		ch <- v
	}
	ch.close()
	return first_or_zero(ch)
}
