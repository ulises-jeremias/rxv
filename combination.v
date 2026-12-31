module rxv

import context
import time

// ---- merge ----------------------------------------------------------------

fn obs_merge_run[T](src1 chan Item[T], src2 chan Item[T], next chan Item[T]) {
	mut src1_done := false
	mut src2_done := false
	for !src1_done || !src2_done {
		if !src1_done {
			mut item := Item[T]{
				has_value: false
				err:       none
			}
			s := src1.try_pop(mut item)
			if s == .success {
				if item.is_error() {
					next <- item
					src1_done = true
					continue
				}
				if item.has_value {
					next <- item
				}
			} else if s == .closed {
				src1_done = true
			}
		}
		if !src2_done {
			mut item := Item[T]{
				has_value: false
				err:       none
			}
			s := src2.try_pop(mut item)
			if s == .success {
				if item.is_error() {
					next <- item
					src2_done = true
					continue
				}
				if item.has_value {
					next <- item
				}
			} else if s == .closed {
				src2_done = true
			}
		}
		if !src1_done || !src2_done {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// merge combines two observables by interleaving their emissions.
pub fn merge[T](mut o1 ObservableImpl[T], mut o2 ObservableImpl[T], opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src1 := o1.ch
	src2 := o2.ch
	spawn obs_merge_run[T](src1, src2, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: context.background()
	}
}

// ---- concat ---------------------------------------------------------------

fn obs_concat_run[T](sources []chan Item[T], next chan Item[T]) {
	for src in sources {
		for {
			mut item := Item[T]{
				has_value: false
				err:       none
			}
			s := src.try_pop(mut item)
			if s == .success {
				if item.is_error() {
					next <- item
					next.close()
					return
				}
				next <- item
			} else if s == .closed {
				break
			} else {
				time.sleep(poll_sleep)
			}
		}
	}
	next.close()
}

// concat concatenates multiple observables sequentially.
pub fn concat[T](observables []&ObservableImpl[T], opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	mut sources := []chan Item[T]{}
	for obs in observables {
		sources << obs.ch
	}
	spawn obs_concat_run[T](sources, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: context.background()
	}
}

// Pair holds two values in source order, even when their types differ.
pub struct Pair[T, U] {
pub:
	first  T
	second U
}

fn obs_pairwise_run[T](src chan Item[T], next chan Item[Pair[T, T]]) {
	defer {
		next.close()
	}
	mut previous := Item[T]{
		err: none
	}
	for {
		mut item := Item[T]{
			err: none
		}
		match src.try_pop(mut item) {
			.closed { return }
			.success {
				if item.is_error() {
					next <- from_error[Pair[T, T]](item.err)
					return
				}
				if !item.has_value {
					continue
				}
				if previous.has_value {
					next <- of[Pair[T, T]](Pair[T, T]{ first: previous.value, second: item.value })
				}
				previous = item
			}
			else { time.sleep(poll_sleep) }
		}
	}
}

// pairwise emits consecutive values as (previous, current), starting with the second value.
pub fn (mut o ObservableImpl[T]) pairwise(opts ...RxOption) &ObservableImpl[Pair[T, T]] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[Pair[T, T]]()
	spawn obs_pairwise_run[T](o.ch, next)
	return &ObservableImpl[Pair[T, T]]{
		ch:     next
		parent: o.parent
	}
}

// Drain a bounded batch so a busy secondary cannot starve the source.
fn obs_latest_updates[U](other chan Item[U], previous Item[U], limit int) (Item[U], bool) {
	mut latest := previous
	for _ in 0 .. limit {
		mut update := Item[U]{
			err: none
		}
		status := other.try_pop(mut update)
		if status != .success {
			return latest, status == .closed
		}
		if update.is_error() {
			return update, true
		}
		if update.has_value {
			latest = update
		}
	}
	return latest, false
}

fn obs_with_latest_from_run[T, U](src chan Item[T], other chan Item[U], next chan Item[Pair[T, U]]) {
	defer {
		next.close()
	}
	mut latest := Item[U]{
		err: none
	}
	mut done := false
	for {
		if !done {
			// Also poll unbuffered updates while the source is idle.
			latest, done = obs_latest_updates[U](other, latest, other.len + 1)
			if latest.is_error() {
				next <- from_error[Pair[T, U]](latest.err)
				return
			}
		}
		mut item := Item[T]{
			err: none
		}
		match src.try_pop(mut item) {
			.closed { return }
			.success {
				if item.is_error() {
					next <- from_error[Pair[T, U]](item.err)
					return
				}
				// A producer may have queued an update and then this item between polls.
				if !done && other.len > 0 {
					latest, done = obs_latest_updates[U](other, latest, other.len)
					if latest.is_error() {
						next <- from_error[Pair[T, U]](latest.err)
						return
					}
				}
				if item.has_value && latest.has_value {
					next <- of[Pair[T, U]](Pair[T, U]{ first: item.value, second: latest.value })
				}
			}
			else { time.sleep(poll_sleep) }
		}
	}
}

// with_latest_from_ pairs each source value with the latest update observed by the worker.
// After reading the source, it rechecks buffered updates and skips the value if none has
// been observed yet. Sends on the two channels have no shared order.
// Closing other retains its last value.
pub fn with_latest_from_[T, U](mut source ObservableImpl[T], mut other ObservableImpl[U], opts ...RxOption) &ObservableImpl[Pair[T, U]] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[Pair[T, U]]()
	spawn obs_with_latest_from_run[T, U](source.ch, other.ch, next)
	return &ObservableImpl[Pair[T, U]]{
		ch:     next
		parent: source.parent
	}
}
