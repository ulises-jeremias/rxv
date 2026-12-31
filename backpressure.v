module rxv

import time

// ---- on_backpressure_block ------------------------------------------------

fn obs_backpressure_block_run[T](src chan Item[T], next chan Item[T], done chan int) {
	defer {
		next.close()
	}
	for {
		mut dv := int(0)
		ds := done.try_pop(mut dv)
		if ds == .success || ds == .closed {
			return
		}
		mut item := Item[T]{
			err: none
		}
		status := src.try_pop(mut item)
		if status == .success {
			if item.is_error() {
				item.send_context(done, next)
				return
			}
			if !item.send_context(done, next) {
				return
			}
		} else if status == .closed {
			return
		} else {
			time.sleep(poll_sleep)
		}
	}
}

// on_backpressure_block forwards items using blocking sends bounded by buffer_size.
// Pass a context via with_context to allow cancelling a blocked producer.
pub fn (mut o ObservableImpl[T]) on_backpressure_block(buffer_size int, opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	cap_size := if buffer_size >= 0 { buffer_size } else { 0 }
	next := chan Item[T]{cap: cap_size}
	mut ctx := if option.ctx.err() is none { option.ctx } else { o.parent }
	spawn obs_backpressure_block_run[T](o.ch, next, ctx.done())
	return &ObservableImpl[T]{
		ch:     next
		parent: ctx
	}
}

// ---- on_backpressure_drop -------------------------------------------------

fn obs_backpressure_drop_run[T](src chan Item[T], next chan Item[T]) {
	defer {
		next.close()
	}
	for {
		mut item := Item[T]{
			err: none
		}
		status := src.try_pop(mut item)
		if status == .success {
			if item.is_error() {
				next <- item
				return
			}
			if item.has_value {
				next.try_push(item)
			}
		} else if status == .closed {
			return
		} else {
			time.sleep(poll_sleep)
		}
	}
}

// on_backpressure_drop drops incoming values when the downstream buffer is full.
// Errors are forwarded without being dropped.
pub fn (mut o ObservableImpl[T]) on_backpressure_drop(buffer_size int, opts ...RxOption) &ObservableImpl[T] {
	_ = parse_options(...opts)
	cap_size := if buffer_size > 0 { buffer_size } else { 1 }
	next := chan Item[T]{cap: cap_size}
	spawn obs_backpressure_drop_run[T](o.ch, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- on_backpressure_buffer -----------------------------------------------

fn obs_backpressure_buffer_run[T](src chan Item[T], next chan Item[T], max_size int) {
	defer {
		next.close()
	}
	mut queue := []Item[T]{}
	mut head := 0
	mut src_done := false
	for !src_done || head < queue.len {
		mut progressed := false
		if !src_done {
			mut item := Item[T]{
				err: none
			}
			status := src.try_pop(mut item)
			if status == .success {
				progressed = true
				if item.is_error() {
					next <- item
					return
				}
				if item.has_value {
					queued := queue.len - head
					if max_size > 0 && queued >= max_size {
						next <- from_error[T](error('backpressure buffer overflow'))
						return
					}
					queue << item
				}
			} else if status == .closed {
				src_done = true
				progressed = true
			}
		}
		if head < queue.len {
			if next.try_push(queue[head]) == .success {
				head++
				progressed = true
				if head == queue.len {
					queue.clear()
					head = 0
				} else if head >= 64 && head * 2 >= queue.len {
					queue = queue[head..].clone()
					head = 0
				}
			}
		}
		if !progressed && (!src_done || head < queue.len) {
			time.sleep(poll_sleep)
		}
	}
}

// on_backpressure_buffer queues items up to max_size (0 = unbounded) while draining downstream.
// Emits a buffer overflow error if max_size > 0 and the queue reaches capacity.
pub fn (mut o ObservableImpl[T]) on_backpressure_buffer(max_size int, opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	spawn obs_backpressure_buffer_run[T](o.ch, next, max_size)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}
