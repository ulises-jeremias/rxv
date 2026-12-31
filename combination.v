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

// ---- zip_ -----------------------------------------------------------------

fn obs_zip_run[T, U](src1 chan Item[T], src2 chan Item[U], next chan Item[Pair[T, U]]) {
	defer {
		next.close()
	}
	mut item1 := Item[T]{
		err: none
	}
	mut item2 := Item[U]{
		err: none
	}
	mut done1 := false
	mut done2 := false
	for {
		if !item1.has_value && !done1 {
			mut candidate := Item[T]{
				err: none
			}
			status := src1.try_pop(mut candidate)
			if status == .success {
				if candidate.is_error() {
					next <- from_error[Pair[T, U]](candidate.err)
					return
				}
				if candidate.has_value {
					item1 = candidate
				}
			} else if status == .closed {
				done1 = true
			}
		}
		if !item2.has_value && !done2 {
			mut candidate := Item[U]{
				err: none
			}
			status := src2.try_pop(mut candidate)
			if status == .success {
				if candidate.is_error() {
					next <- from_error[Pair[T, U]](candidate.err)
					return
				}
				if candidate.has_value {
					item2 = candidate
				}
			} else if status == .closed {
				done2 = true
			}
		}
		if item1.has_value && item2.has_value {
			next <- of[Pair[T, U]](Pair[T, U]{
				first:  item1.value
				second: item2.value
			})
			item1 = Item[T]{
				err: none
			}
			item2 = Item[U]{
				err: none
			}
			continue
		}
		if (done1 && !item1.has_value) || (done2 && !item2.has_value) {
			return
		}
		time.sleep(poll_sleep)
	}
}

// zip_ pairs items from two observables at the same index and completes when either ends.
pub fn zip_[T, U](mut o1 ObservableImpl[T], mut o2 ObservableImpl[U], opts ...RxOption) &ObservableImpl[Pair[T, U]] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[Pair[T, U]]()
	spawn obs_zip_run[T, U](o1.ch, o2.ch, next)
	return &ObservableImpl[Pair[T, U]]{
		ch:     next
		parent: o1.parent
	}
}

// ---- combine_latest_ ------------------------------------------------------

fn obs_combine_latest_run[T, U](src1 chan Item[T], src2 chan Item[U], next chan Item[Pair[T, U]]) {
	defer {
		next.close()
	}
	mut latest1 := Item[T]{
		err: none
	}
	mut latest2 := Item[U]{
		err: none
	}
	mut done1 := false
	mut done2 := false
	for !done1 || !done2 {
		mut updated := false
		if !done1 {
			mut item := Item[T]{
				err: none
			}
			status := src1.try_pop(mut item)
			if status == .success {
				if item.is_error() {
					next <- from_error[Pair[T, U]](item.err)
					return
				}
				if item.has_value {
					latest1 = item
					updated = true
					if latest2.has_value {
						next <- of[Pair[T, U]](Pair[T, U]{
							first:  latest1.value
							second: latest2.value
						})
					}
				}
			} else if status == .closed {
				done1 = true
			}
		}
		if !done2 {
			mut item := Item[U]{
				err: none
			}
			status := src2.try_pop(mut item)
			if status == .success {
				if item.is_error() {
					next <- from_error[Pair[T, U]](item.err)
					return
				}
				if item.has_value {
					latest2 = item
					updated = true
					if latest1.has_value {
						next <- of[Pair[T, U]](Pair[T, U]{
							first:  latest1.value
							second: latest2.value
						})
					}
				}
			} else if status == .closed {
				done2 = true
			}
		}
		if !updated && (!done1 || !done2) {
			time.sleep(poll_sleep)
		}
	}
}

// combine_latest_ emits the latest pair whenever either observable emits once both have values.
pub fn combine_latest_[T, U](mut o1 ObservableImpl[T], mut o2 ObservableImpl[U], opts ...RxOption) &ObservableImpl[Pair[T, U]] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[Pair[T, U]]()
	spawn obs_combine_latest_run[T, U](o1.ch, o2.ch, next)
	return &ObservableImpl[Pair[T, U]]{
		ch:     next
		parent: o1.parent
	}
}

// ---- fork_join_ -----------------------------------------------------------

fn obs_fork_join_run[T](sources []chan Item[T], next chan Item[[]T]) {
	defer {
		next.close()
	}
	if sources.len == 0 {
		return
	}
	mut last := []T{len: sources.len}
	mut has_last := []bool{len: sources.len}
	mut done := []bool{len: sources.len}
	mut remaining := sources.len
	for remaining > 0 {
		mut progressed := false
		for i, src in sources {
			if done[i] {
				continue
			}
			mut item := Item[T]{
				err: none
			}
			status := src.try_pop(mut item)
			if status == .success {
				progressed = true
				if item.is_error() {
					next <- from_error[[]T](item.err)
					return
				}
				if item.has_value {
					last[i] = item.value
					has_last[i] = true
				}
			} else if status == .closed {
				done[i] = true
				remaining--
				progressed = true
			}
		}
		if !progressed && remaining > 0 {
			time.sleep(poll_sleep)
		}
	}
	for ok in has_last {
		if !ok {
			return
		}
	}
	next <- of[[]T](last)
}

// fork_join_ waits for all observables to complete and emits their final values in order.
// If any observable completes without emitting a value, fork_join_ completes empty.
pub fn fork_join_[T](observables []&ObservableImpl[T], opts ...RxOption) &ObservableImpl[[]T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[[]T]()
	mut sources := []chan Item[T]{cap: observables.len}
	for obs in observables {
		sources << obs.ch
	}
	spawn obs_fork_join_run[T](sources, next)
	return &ObservableImpl[[]T]{
		ch:     next
		parent: context.background()
	}
}

// ---- amb ------------------------------------------------------------------

fn obs_amb_run[T](sources []chan Item[T], next chan Item[T]) {
	defer {
		next.close()
	}
	if sources.len == 0 {
		return
	}
	mut winner := -1
	mut closed := []bool{len: sources.len}
	mut remaining := sources.len
	for winner < 0 && remaining > 0 {
		mut progressed := false
		for i, src in sources {
			if closed[i] {
				continue
			}
			mut item := Item[T]{
				err: none
			}
			status := src.try_pop(mut item)
			if status == .success {
				winner = i
				next <- item
				if item.is_error() {
					return
				}
				progressed = true
				break
			} else if status == .closed {
				closed[i] = true
				remaining--
				progressed = true
			}
		}
		if winner < 0 && !progressed && remaining > 0 {
			time.sleep(poll_sleep)
		}
	}
	if winner < 0 {
		return
	}
	win_src := sources[winner]
	for {
		mut item := Item[T]{
			err: none
		}
		status := win_src.try_pop(mut item)
		if status == .success {
			next <- item
			if item.is_error() {
				return
			}
		} else if status == .closed {
			return
		} else {
			time.sleep(poll_sleep)
		}
	}
}

// amb emits items solely from the first observable to emit a value or error.
pub fn amb[T](observables ...&ObservableImpl[T]) &ObservableImpl[T] {
	option := parse_options()
	next := option.build_channel_t[T]()
	mut sources := []chan Item[T]{cap: observables.len}
	for obs in observables {
		sources << obs.ch
	}
	spawn obs_amb_run[T](sources, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: context.background()
	}
}

// ---- merge_many / merge_all / merge_map_ ----------------------------------

fn obs_merge_many_run[T](sources []chan Item[T], next chan Item[T]) {
	defer {
		next.close()
	}
	if sources.len == 0 {
		return
	}
	mut done := []bool{len: sources.len}
	mut remaining := sources.len
	for remaining > 0 {
		mut progressed := false
		for i, src in sources {
			if done[i] {
				continue
			}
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
					next <- item
				}
			} else if status == .closed {
				done[i] = true
				remaining--
				progressed = true
			}
		}
		if !progressed && remaining > 0 {
			time.sleep(poll_sleep)
		}
	}
}

// merge_many interleaves emissions from any number of observables.
pub fn merge_many[T](observables []&ObservableImpl[T], opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	mut sources := []chan Item[T]{cap: observables.len}
	for obs in observables {
		sources << obs.ch
	}
	spawn obs_merge_many_run[T](sources, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: context.background()
	}
}

fn obs_merge_all_run[T](outer chan Item[&ObservableImpl[T]], next chan Item[T]) {
	defer {
		next.close()
	}
	mut inners := []chan Item[T]{}
	mut outer_done := false
	for !outer_done || inners.len > 0 {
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
					inners << inner_obs.value.observe()
				}
			} else if status == .closed {
				outer_done = true
				progressed = true
			}
		}
		mut i := 0
		for i < inners.len {
			mut item := Item[T]{
				err: none
			}
			status := inners[i].try_pop(mut item)
			if status == .success {
				progressed = true
				if item.is_error() {
					next <- item
					return
				}
				if item.has_value {
					next <- item
				}
				i++
			} else if status == .closed {
				inners.delete(i)
				progressed = true
			} else {
				i++
			}
		}
		if !progressed && (!outer_done || inners.len > 0) {
			time.sleep(poll_sleep)
		}
	}
}

// merge_all flattens an observable of observables by merging inner emissions concurrently.
pub fn merge_all[T](mut o ObservableImpl[&ObservableImpl[T]], opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	spawn obs_merge_all_run[T](o.ch, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

fn obs_merge_map_run[T, U](src chan Item[T], mapper fn (t T) &ObservableImpl[U], next chan Item[U]) {
	defer {
		next.close()
	}
	mut inners := []chan Item[U]{}
	mut outer_done := false
	for !outer_done || inners.len > 0 {
		mut progressed := false
		if !outer_done {
			mut item := Item[T]{
				err: none
			}
			status := src.try_pop(mut item)
			if status == .success {
				progressed = true
				if item.is_error() {
					next <- from_error[U](item.err)
					return
				}
				if item.has_value {
					mut inner := mapper(item.value)
					inners << inner.observe()
				}
			} else if status == .closed {
				outer_done = true
				progressed = true
			}
		}
		mut i := 0
		for i < inners.len {
			mut inner_item := Item[U]{
				err: none
			}
			status := inners[i].try_pop(mut inner_item)
			if status == .success {
				progressed = true
				if inner_item.is_error() {
					next <- inner_item
					return
				}
				if inner_item.has_value {
					next <- inner_item
				}
				i++
			} else if status == .closed {
				inners.delete(i)
				progressed = true
			} else {
				i++
			}
		}
		if !progressed && (!outer_done || inners.len > 0) {
			time.sleep(poll_sleep)
		}
	}
}

// merge_map_ maps each item to an observable and merges all inner observables concurrently.
pub fn merge_map_[T, U](mut o ObservableImpl[T], mapper fn (t T) &ObservableImpl[U], opts ...RxOption) &ObservableImpl[U] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[U]()
	spawn obs_merge_map_run[T, U](o.ch, mapper, next)
	return &ObservableImpl[U]{
		ch:     next
		parent: o.parent
	}
}
