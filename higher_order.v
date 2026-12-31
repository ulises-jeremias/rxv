module rxv

import time

// ---- switch_latest --------------------------------------------------------

fn obs_switch_latest_run[T](outer chan Item[&ObservableImpl[T]], next chan Item[T]) {
	defer {
		next.close()
	}
	mut has_active := false
	mut active := chan Item[T]{}
	mut outer_done := false
	for !outer_done || has_active {
		mut progressed := false
		if !outer_done {
			mut inner_obs := Item[&ObservableImpl[T]]{
				err: none
			}
			status := outer.try_pop(mut inner_obs)
			if status == .success {
				progressed = true
				if inner_obs.is_error() {
					next <- from_error[T](inner_obs.err)
					return
				}
				if inner_obs.has_value {
					active = inner_obs.value.observe()
					has_active = true
				}
			} else if status == .closed {
				outer_done = true
				progressed = true
			}
		}
		if has_active {
			mut item := Item[T]{
				err: none
			}
			status := active.try_pop(mut item)
			if status == .success {
				progressed = true
				if item.is_error() {
					next <- item
					return
				}
				if item.has_value {
					next <- item
				}
			} else if status == .closed {
				has_active = false
				progressed = true
			}
		}
		if !progressed && (!outer_done || has_active) {
			time.sleep(poll_sleep)
		}
	}
}

// switch_latest emits items only from the most recently emitted inner observable.
pub fn switch_latest[T](mut o ObservableImpl[&ObservableImpl[T]], opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	spawn obs_switch_latest_run[T](o.ch, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- group_by_ ------------------------------------------------------------

// GroupedObservable pairs a group key with the observable of items sharing that key.
pub struct GroupedObservable[T, K] {
pub:
	key        K
	observable &ObservableImpl[T]
}

fn obs_group_by_run[T, K](src chan Item[T], key_fn fn (T) K, next chan Item[GroupedObservable[T, K]], group_buf int) {
	mut groups := map[string]chan Item[T]{}
	defer {
		for _, gch in groups {
			gch.close()
		}
		next.close()
	}
	for {
		mut item := Item[T]{
			err: none
		}
		status := src.try_pop(mut item)
		if status == .success {
			if item.is_error() {
				for _, gch in groups {
					gch <- item
				}
				next <- from_error[GroupedObservable[T, K]](item.err)
				return
			}
			if !item.has_value {
				continue
			}
			key := key_fn(item.value)
			key_str := '${key}'
			if key_str !in groups {
				gch := chan Item[T]{cap: group_buf}
				groups[key_str] = gch
				next <- of[GroupedObservable[T, K]](GroupedObservable[T, K]{
					key:        key
					observable: &ObservableImpl[T]{
						ch: gch
					}
				})
			}
			groups[key_str] <- item
		} else if status == .closed {
			return
		} else {
			time.sleep(poll_sleep)
		}
	}
}

// group_by_ partitions source items into inner observables keyed by key_fn.
pub fn group_by_[T, K](mut o ObservableImpl[T], key_fn fn (T) K, opts ...RxOption) &ObservableImpl[GroupedObservable[T, K]] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[GroupedObservable[T, K]]()
	group_buf := if option.buffer_size > 0 { option.buffer_size } else { 64 }
	spawn obs_group_by_run[T, K](o.ch, key_fn, next, group_buf)
	return &ObservableImpl[GroupedObservable[T, K]]{
		ch:     next
		parent: o.parent
	}
}

// ---- window ---------------------------------------------------------------

fn obs_window_run[T](src chan Item[T], next chan Item[&ObservableImpl[T]], count int) {
	defer {
		next.close()
	}
	if count <= 0 {
		return
	}
	mut current := chan Item[T]{}
	mut current_open := false
	mut in_window := 0
	for {
		mut item := Item[T]{
			err: none
		}
		status := src.try_pop(mut item)
		if status == .success {
			if item.is_error() {
				if current_open {
					current <- item
					current.close()
				}
				next <- from_error[&ObservableImpl[T]](item.err)
				return
			}
			if !item.has_value {
				continue
			}
			if !current_open {
				current = chan Item[T]{cap: count}
				current_open = true
				in_window = 0
				next <- of[&ObservableImpl[T]](&ObservableImpl[T]{
					ch: current
				})
			}
			current <- item
			in_window++
			if in_window >= count {
				current.close()
				current_open = false
			}
		} else if status == .closed {
			if current_open {
				current.close()
			}
			return
		} else {
			time.sleep(poll_sleep)
		}
	}
}

// window splits the source observable into consecutive inner observables of up to count items.
pub fn (mut o ObservableImpl[T]) window(count int, opts ...RxOption) &ObservableImpl[&ObservableImpl[T]] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[&ObservableImpl[T]]()
	spawn obs_window_run[T](o.ch, next, count)
	return &ObservableImpl[&ObservableImpl[T]]{
		ch:     next
		parent: o.parent
	}
}

// ---- buffer / buffer_with_time --------------------------------------------

fn obs_buffer_run[T](src chan Item[T], next chan Item[[]T], count int) {
	defer {
		next.close()
	}
	if count <= 0 {
		return
	}
	mut buf := []T{cap: count}
	for {
		mut item := Item[T]{
			err: none
		}
		status := src.try_pop(mut item)
		if status == .success {
			if item.is_error() {
				next <- from_error[[]T](item.err)
				return
			}
			if !item.has_value {
				continue
			}
			buf << item.value
			if buf.len >= count {
				next <- of[[]T](buf.clone())
				buf.clear()
			}
		} else if status == .closed {
			if buf.len > 0 {
				next <- of[[]T](buf.clone())
			}
			return
		} else {
			time.sleep(poll_sleep)
		}
	}
}

// buffer collects items into slices of size count and flushes any remainder on completion.
pub fn (mut o ObservableImpl[T]) buffer(count int, opts ...RxOption) &ObservableImpl[[]T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[[]T]()
	spawn obs_buffer_run[T](o.ch, next, count)
	return &ObservableImpl[[]T]{
		ch:     next
		parent: o.parent
	}
}

fn obs_buffer_with_time_run[T](src chan Item[T], next chan Item[[]T], period_ns u64) {
	defer {
		next.close()
	}
	if period_ns == 0 {
		return
	}
	mut buf := []T{}
	mut window_start := time.sys_mono_now()
	for {
		mut item := Item[T]{
			err: none
		}
		status := src.try_pop(mut item)
		if status == .success {
			if item.is_error() {
				next <- from_error[[]T](item.err)
				return
			}
			if item.has_value {
				buf << item.value
			}
		} else if status == .closed {
			if buf.len > 0 {
				next <- of[[]T](buf.clone())
			}
			return
		} else {
			time.sleep(poll_sleep)
		}
		now := time.sys_mono_now()
		if now - window_start >= period_ns {
			if buf.len > 0 {
				next <- of[[]T](buf.clone())
				buf.clear()
			}
			window_start = now
		}
	}
}

// buffer_with_time collects items emitted within each period_ms window into slices.
pub fn (mut o ObservableImpl[T]) buffer_with_time(period_ms int, opts ...RxOption) &ObservableImpl[[]T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[[]T]()
	period_ns := if period_ms > 0 { u64(period_ms) * u64(time.millisecond) } else { u64(0) }
	spawn obs_buffer_with_time_run[T](o.ch, next, period_ns)
	return &ObservableImpl[[]T]{
		ch:     next
		parent: o.parent
	}
}
