module rxv

import context
import time

@[heap]
pub struct ObservableImpl[T] {
mut:
	ch     chan Item[T]
	parent context.Context
}

pub fn (o ObservableImpl[T]) str() string {
	return 'Observable[T]'
}

pub fn (o &ObservableImpl[T]) observe(opts ...RxOption) chan Item[T] {
	return o.ch
}

const poll_sleep = 10 * time.microsecond

// TimeInterval contains a source value and the elapsed time since the
// previous source value. The first interval is zero.
pub struct TimeInterval[T] {
pub:
	value    T
	interval time.Duration
}

// Timestamp contains a source value and the wall-clock time at which it was
// observed.
pub struct Timestamp[T] {
pub:
	value     T
	timestamp time.Time
}

fn obs_time_interval_run[T](src chan Item[T], next chan Item[TimeInterval[T]]) {
	mut previous := i64(0)
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- from_error[TimeInterval[T]](item.err)
				break
			}
			now := time.now().unix_nano() / 1000
			interval := if previous > 0 {
				time.Duration(now - previous) * time.microsecond
			} else {
				time.Duration(0)
			}
			previous = now
			next <- of[TimeInterval[T]](TimeInterval[T]{
				value:    item.get_value()
				interval: interval
			})
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// time_interval annotates each value with the elapsed time since the
// previous value.
pub fn (mut o ObservableImpl[T]) time_interval(opts ...RxOption) &ObservableImpl[TimeInterval[T]] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[TimeInterval[T]]()
	spawn obs_time_interval_run[T](o.ch, next)
	return &ObservableImpl[TimeInterval[T]]{
		ch:     next
		parent: o.parent
	}
}

fn obs_timestamp_run[T](src chan Item[T], next chan Item[Timestamp[T]]) {
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- from_error[Timestamp[T]](item.err)
				break
			}
			next <- of[Timestamp[T]](Timestamp[T]{
				value:     item.get_value()
				timestamp: time.now()
			})
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// timestamp annotates each value with the current wall-clock time.
pub fn (mut o ObservableImpl[T]) timestamp(opts ...RxOption) &ObservableImpl[Timestamp[T]] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[Timestamp[T]]()
	spawn obs_timestamp_run[T](o.ch, next)
	return &ObservableImpl[Timestamp[T]]{
		ch:     next
		parent: o.parent
	}
}

// ---- filter ----------------------------------------------------------------

fn obs_filter_run[T](predicate PredicateFn[T], src chan Item[T], next chan Item[T]) {
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value && predicate(item.get_value()) {
				next <- item
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

pub fn (mut o ObservableImpl[T]) filter(predicate PredicateFn[T], opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_filter_run[T](predicate, src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- take -----------------------------------------------------------------

fn obs_take_run[T](n u32, src chan Item[T], next chan Item[T]) {
	mut count := u32(0)
	for count < n {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			next <- item
			count++
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

pub fn (mut o ObservableImpl[T]) take(n u32, opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_take_run[T](n, src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

fn obs_take_while_run[T](predicate PredicateFn[T], src chan Item[T], next chan Item[T]) {
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if !predicate(item.get_value()) {
				break
			}
			next <- item
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// take_while emits source values while predicate remains true.
pub fn (mut o ObservableImpl[T]) take_while(predicate PredicateFn[T], opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	spawn obs_take_while_run[T](predicate, o.ch, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

fn obs_take_until_run[T, U](src chan Item[T], notifier chan Item[U], next chan Item[T]) {
	for {
		mut signal := Item[U]{
			has_value: false
			err:       none
		}
		if notifier.try_pop(mut signal) == .success {
			break
		}
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			next <- item
			if item.is_error() {
				break
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// take_until emits source values until the notifier emits any item.
pub fn take_until[T, U](mut o ObservableImpl[T], mut notifier ObservableImpl[U], opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	spawn obs_take_until_run[T, U](o.ch, notifier.ch, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

fn obs_skip_while_run[T](predicate PredicateFn[T], src chan Item[T], next chan Item[T]) {
	mut skipping := true
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if skipping && predicate(item.get_value()) {
				continue
			}
			skipping = false
			next <- item
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// skip_while suppresses source values while predicate remains true.
pub fn (mut o ObservableImpl[T]) skip_while(predicate PredicateFn[T], opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	spawn obs_skip_while_run[T](predicate, o.ch, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

fn obs_skip_until_run[T, U](src chan Item[T], notifier chan Item[U], next chan Item[T]) {
	mut skipping := true
	for {
		if skipping {
			mut signal := Item[U]{
				has_value: false
				err:       none
			}
			if notifier.try_pop(mut signal) == .success {
				skipping = false
			}
		}
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if !skipping {
				next <- item
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// skip_until suppresses source values until the notifier emits any item.
pub fn skip_until[T, U](mut o ObservableImpl[T], mut notifier ObservableImpl[U], opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	spawn obs_skip_until_run[T, U](o.ch, notifier.ch, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- start_with -----------------------------------------------------------

fn obs_start_with_run[T](prefix []T, src chan Item[T], next chan Item[T]) {
	for value in prefix {
		next <- of[T](value)
	}
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			next <- item
			if item.is_error() {
				break
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// start_with prepends values to the source sequence.
pub fn (mut o ObservableImpl[T]) start_with(items ...T) &ObservableImpl[T] {
	option := parse_options()
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_start_with_run[T](items.clone(), src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- tap ------------------------------------------------------------------

fn obs_tap_run[T](side_effect NextFn[T], src chan Item[T], next chan Item[T]) {
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.has_value {
				side_effect(item.get_value())
			}
			next <- item
			if item.is_error() {
				break
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// tap runs a side effect for each value and forwards the source unchanged.
pub fn (mut o ObservableImpl[T]) tap(side_effect NextFn[T]) &ObservableImpl[T] {
	option := parse_options()
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_tap_run[T](side_effect, src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- ignore_elements ------------------------------------------------------

fn obs_ignore_elements_run[T](src chan Item[T], next chan Item[T]) {
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// ignore_elements discards values and preserves source errors/completion.
pub fn (mut o ObservableImpl[T]) ignore_elements() &ObservableImpl[T] {
	option := parse_options()
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_ignore_elements_run[T](src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- for_each -------------------------------------------------------------

fn obs_for_each_bridge[T](bridge chan Item[T], src chan Item[T], signal chan int) {
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				break
			}
			if item.has_value {
				bridge <- item
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	bridge.close()
	signal <- 0
	signal.close()
}

pub fn (mut o ObservableImpl[T]) for_each(next_fn NextFn[T], err_fn ErrFn, completed_fn CompletedFn, opts ...RxOption) chan int {
	mut option := parse_options(...opts)
	src := o.ch
	signal := chan int{cap: 1}

	bridge := option.build_channel_t[T]()
	spawn obs_for_each_bridge[T](bridge, src, signal)

	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		sv := bridge.try_pop(mut item)
		if sv == .success {
			next_fn(item.get_value())
		} else if sv == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}

	completed_fn()
	return signal
}

// ---- map ------------------------------------------------------------------
// NOTE: map_ is a free function (not a method) because V 0.5.x does not
// support methods with additional type parameters beyond the receiver's T.

fn obs_map_run[T, U](apply MapFn[T, U], src chan Item[T], next chan Item[U]) {
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- from_error[U](item.err)
				continue
			}
			if item.has_value {
				if result := apply(item.get_value()) {
					next <- of[U](result)
				} else {
					next <- from_error[U](error('map function returned no value'))
				}
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

pub fn map_[T, U](mut o ObservableImpl[T], apply MapFn[T, U], opts ...RxOption) &ObservableImpl[U] {
	mut option := parse_options(...opts)
	next := chan Item[U]{cap: option.buffer_size}
	src := o.ch
	spawn obs_map_run[T, U](apply, src, next)
	return &ObservableImpl[U]{
		ch:     next
		parent: o.parent
	}
}

// ---- scan -----------------------------------------------------------------
// Free function — see map_ note above.

fn obs_scan_run[T, U](seed U, accumulator fn (acc U, val T) U, src chan Item[T], next chan Item[U]) {
	mut acc := seed
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- from_error[U](item.err)
				continue
			}
			if item.has_value {
				acc = accumulator(acc, item.get_value())
				next <- of[U](acc)
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// scan_ applies an accumulator over the stream, emitting each intermediate result.
pub fn scan_[T, U](mut o ObservableImpl[T], seed U, accumulator fn (acc U, val T) U, opts ...RxOption) &ObservableImpl[U] {
	mut option := parse_options(...opts)
	next := chan Item[U]{cap: option.buffer_size}
	src := o.ch
	spawn obs_scan_run[T, U](seed, accumulator, src, next)
	return &ObservableImpl[U]{
		ch:     next
		parent: o.parent
	}
}

// ---- reduce ---------------------------------------------------------------
// Free function — see map_ note above.

fn obs_reduce_run[T, U](seed U, accumulator fn (acc U, val T) U, src chan Item[T], next chan Item[U]) {
	mut acc := seed
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- from_error[U](item.err)
				break
			}
			if item.has_value {
				acc = accumulator(acc, item.get_value())
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next <- of[U](acc)
	next.close()
}

// reduce_ applies an accumulator over the entire stream, emitting only the final value.
pub fn reduce_[T, U](mut o ObservableImpl[T], seed U, accumulator fn (acc U, val T) U, opts ...RxOption) &ObservableImpl[U] {
	mut option := parse_options(...opts)
	next := chan Item[U]{cap: option.buffer_size}
	src := o.ch
	spawn obs_reduce_run[T, U](seed, accumulator, src, next)
	return &ObservableImpl[U]{
		ch:     next
		parent: o.parent
	}
}

// ---- count ----------------------------------------------------------------

fn obs_count_run[T](src chan Item[T], next chan Item[int]) {
	mut n := 0
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- from_error[int](item.err)
				break
			}
			if item.has_value {
				n++
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next <- of[int](n)
	next.close()
}

// count_ returns an Observable emitting the number of items emitted by the source.
pub fn count_[T](mut o ObservableImpl[T], opts ...RxOption) &ObservableImpl[int] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[int]()
	src := o.ch
	spawn obs_count_run[T](src, next)
	return &ObservableImpl[int]{
		ch:     next
		parent: o.parent
	}
}

// ---- distinct --------------------------------------------------------------

fn obs_distinct_run[T](src chan Item[T], next chan Item[T]) {
	mut seen := map[string]bool{}
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value {
				key := '${item.get_value()}'
				if !seen[key] {
					seen[key] = true
					next <- item
				}
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// distinct suppresses duplicate items, emitting only items not previously seen.
pub fn (mut o ObservableImpl[T]) distinct(opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_distinct_run[T](src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- distinct_until_changed -----------------------------------------------

fn obs_distinct_until_changed_run[T](src chan Item[T], next chan Item[T]) {
	mut has_prev := false
	mut prev := T{}
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value {
				val := item.get_value()
				if !has_prev || prev != val {
					unsafe {
						prev = val
					}
					has_prev = true
					next <- item
				}
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// distinct_until_changed suppresses consecutive duplicate items.
pub fn (mut o ObservableImpl[T]) distinct_until_changed(opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_distinct_until_changed_run[T](src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- first / last --------------------------------------------------------

fn obs_first_run[T](src chan Item[T], next chan Item[T]) {
	mut found := false
	for !found {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value {
				next <- item
				found = true
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// first emits only the first item from the source.
pub fn (mut o ObservableImpl[T]) first(opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_first_run[T](src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

fn obs_last_run[T](src chan Item[T], next chan Item[T]) {
	mut last := Item[T]{
		has_value: false
		err:       none
	}
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value {
				last = item
			}
		} else if s == .closed {
			if last.has_value {
				next <- last
			}
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// last emits only the last item from the source.
pub fn (mut o ObservableImpl[T]) last(opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_last_run[T](src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- default_if_empty -----------------------------------------------------

fn obs_default_if_empty_run[T](default_value T, src chan Item[T], next chan Item[T]) {
	mut has_value := false
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value {
				has_value = true
			}
			next <- item
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	if !has_value {
		next <- of[T](default_value)
	}
	next.close()
}

// default_if_empty emits default_value if the source completes without values.
pub fn (mut o ObservableImpl[T]) default_if_empty(default_value T) &ObservableImpl[T] {
	option := parse_options()
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_default_if_empty_run[T](default_value, src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- skip ----------------------------------------------------------------

fn obs_skip_run[T](n u32, src chan Item[T], next chan Item[T]) {
	mut skipped := u32(0)
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value {
				if skipped < n {
					skipped++
				} else {
					next <- item
				}
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// skip suppresses the first n items emitted by the source.
pub fn (mut o ObservableImpl[T]) skip(n u32, opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_skip_run[T](n, src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- take_last -----------------------------------------------------------

fn obs_take_last_run[T](n u32, src chan Item[T], next chan Item[T]) {
	mut window := []Item[T]{}
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value {
				window << item
				if window.len > int(n) {
					window.delete(0)
				}
			}
		} else if s == .closed {
			for i in 0 .. window.len {
				next <- window[i]
			}
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// take_last emits only the last n items from the source.
pub fn (mut o ObservableImpl[T]) take_last(n u32, opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_take_last_run[T](n, src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- contains -------------------------------------------------------------

fn obs_contains_run[T](pred PredicateFn[T], src chan Item[T], next chan Item[bool]) {
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- of[bool](false)
				break
			}
			if item.has_value && pred(item.get_value()) {
				next <- of[bool](true)
				break
			}
		} else if s == .closed {
			next <- of[bool](false)
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// contains returns true if the source emits an item that satisfies the predicate.
pub fn (mut o ObservableImpl[T]) contains(pred PredicateFn[T], opts ...RxOption) &ObservableImpl[bool] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[bool]()
	src := o.ch
	spawn obs_contains_run[T](pred, src, next)
	return &ObservableImpl[bool]{
		ch:     next
		parent: o.parent
	}
}

// ---- is_empty -------------------------------------------------------------

fn obs_is_empty_run[T](src chan Item[T], next chan Item[bool]) {
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- of[bool](false)
				break
			}
			if item.has_value {
				next <- of[bool](false)
				break
			}
		} else if s == .closed {
			next <- of[bool](true)
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// is_empty returns true if the source Observable completes without emitting any item.
pub fn (mut o ObservableImpl[T]) is_empty(opts ...RxOption) &ObservableImpl[bool] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[bool]()
	src := o.ch
	spawn obs_is_empty_run[T](src, next)
	return &ObservableImpl[bool]{
		ch:     next
		parent: o.parent
	}
}

// ---- element_at -----------------------------------------------------------

fn obs_element_at_run[T](index u32, src chan Item[T], next chan Item[T]) {
	mut idx := u32(0)
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value {
				if idx == index {
					next <- item
					break
				}
				idx++
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// element_at returns the item at the specified index or errors if out of bounds.
pub fn (mut o ObservableImpl[T]) element_at(index u32, opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_element_at_run[T](index, src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- all -----------------------------------------------------------------

fn obs_all_run[T](pred PredicateFn[T], src chan Item[T], next chan Item[bool]) {
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- of[bool](false)
				break
			}
			if item.has_value && !pred(item.get_value()) {
				next <- of[bool](false)
				break
			}
		} else if s == .closed {
			next <- of[bool](true)
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// all returns true if all items satisfy the predicate.
pub fn (mut o ObservableImpl[T]) all(pred PredicateFn[T], opts ...RxOption) &ObservableImpl[bool] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[bool]()
	src := o.ch
	spawn obs_all_run[T](pred, src, next)
	return &ObservableImpl[bool]{
		ch:     next
		parent: o.parent
	}
}

// ---- any -----------------------------------------------------------------

fn obs_any_run[T](pred PredicateFn[T], src chan Item[T], next chan Item[bool]) {
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- of[bool](false)
				break
			}
			if item.has_value && pred(item.get_value()) {
				next <- of[bool](true)
				break
			}
		} else if s == .closed {
			next <- of[bool](false)
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// any returns true if at least one item satisfies the predicate.
pub fn (mut o ObservableImpl[T]) any(pred PredicateFn[T], opts ...RxOption) &ObservableImpl[bool] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[bool]()
	src := o.ch
	spawn obs_any_run[T](pred, src, next)
	return &ObservableImpl[bool]{
		ch:     next
		parent: o.parent
	}
}

// ---- find ----------------------------------------------------------------

fn obs_find_run[T](pred PredicateFn[T], src chan Item[T], next chan Item[T]) {
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value && pred(item.get_value()) {
				next <- item
				break
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next.close()
}

// find returns the first item that satisfies the predicate.
pub fn (mut o ObservableImpl[T]) find(pred PredicateFn[T], opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_find_run[T](pred, src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- timeout --------------------------------------------------------------
// NOTE: timeout_ms granularity is ~10µs poll intervals.
// A value of 0 disables the timeout.

fn obs_timeout_run[T](timeout_ms int, src chan Item[T], next chan Item[T]) {
	mut elapsed_us := i64(0)
	limit_us := i64(timeout_ms) * 1000
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			elapsed_us = 0
			next <- item
			if item.is_error() {
				break
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
			elapsed_us += i64(poll_sleep / time.microsecond)
			if limit_us > 0 && elapsed_us >= limit_us {
				next <- from_error[T](error('timeout after ${timeout_ms}ms'))
				break
			}
		}
	}
	next.close()
}

// timeout emits an error if no item is received within `timeout_ms` milliseconds.
pub fn (mut o ObservableImpl[T]) timeout(timeout_ms int, opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_timeout_run[T](timeout_ms, src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// debounce emits an item only after the specified delay has passed without any other item.
pub fn debounce_[T](mut o ObservableImpl[T], delay_ms int, opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	debounce[T](delay_ms, src, next, o.parent.done())
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

fn debounce[T](delay_ms int, src chan Item[T], next chan Item[T], done chan int) {
	spawn debounce_inner[T](delay_ms, src, next, done)
}

fn debounce_inner[T](delay_ms int, src chan Item[T], next chan Item[T], done chan int) {
	mut last_item := Item[T]{
		has_value: false
		err:       none
	}
	mut has_last := false
	mut timer_started := false
	mut timer_start_time := i64(0)
	for {
		if has_last && timer_started {
			elapsed := time.now().unix_nano() / 1000 - timer_start_time
			if elapsed >= i64(delay_ms) * 1_000 {
				next <- last_item
				has_last = false
				timer_started = false
			}
		}
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value {
				last_item = item
				has_last = true
				timer_started = true
				timer_start_time = time.now().unix_nano() / 1000
			}
		} else if s == .closed {
			if has_last {
				next <- last_item
			}
			break
		} else {
			select {
				_ := <-done {
					break
				}
				else {
					time.sleep(poll_sleep)
				}
			}
		}
	}
	next.close()
}

// ---- sample ---------------------------------------------------------------

fn sample_[T](period_ms int, src chan Item[T], next chan Item[T], done chan int) {
	spawn sample_worker[T](period_ms, src, next, done)
}

fn sample_worker[T](period_ms int, src chan Item[T], next chan Item[T], done chan int) {
	mut last_item := Item[T]{
		has_value: false
		err:       none
	}
	mut has_last := false
	mut last_sent_time := i64(0)
	mut period_us := i64(period_ms) * 1000
	for {
		now := time.now().unix_nano() / 1000
		if has_last && (now - last_sent_time) >= period_us {
			next <- last_item
			last_sent_time = now
			has_last = false
		}
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value {
				last_item = item
				has_last = true
			}
		} else if s == .closed {
			break
		} else {
			select {
				_ := <-done {
					break
				}
				else {
					time.sleep(poll_sleep)
				}
			}
		}
	}
	next.close()
}

// sample emits the most recent item at the specified periodic interval.
pub fn sample[T](mut o ObservableImpl[T], period_ms int, opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	sample_[T](period_ms, src, next, o.parent.done())
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// throttle_first emits the first item, then ignores subsequent items until delay expires.
pub fn throttle_first_[T](mut o ObservableImpl[T], delay_ms int, opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	throttle_first[T](delay_ms, src, next, o.parent.done())
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

fn throttle_first[T](delay_ms int, src chan Item[T], next chan Item[T], done chan int) {
	spawn throttle_first_worker[T](delay_ms, src, next, done)
}

fn throttle_first_worker[T](delay_ms int, src chan Item[T], next chan Item[T], done chan int) {
	mut blocked := false
	mut block_start := i64(0)
	mut blocked_duration := i64(delay_ms) * 1_000
	for {
		if blocked {
			elapsed := time.now().unix_nano() / 1000 - block_start
			if elapsed >= blocked_duration {
				blocked = false
			}
		}
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value && !blocked {
				next <- item
				blocked = true
				block_start = time.now().unix_nano() / 1000
			}
		} else if s == .closed {
			break
		} else {
			select {
				_ := <-done {
					break
				}
				else {
					time.sleep(poll_sleep)
				}
			}
		}
	}
	next.close()
}

// ---- min/max --------------------------------------------------------------

fn obs_extreme_run[T](less fn (a T, b T) bool, find_max bool, src chan Item[T], next chan Item[T]) {
	mut best := T{}
	mut has_best := false
	for {
		mut item := Item[T]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- item
				break
			}
			if item.has_value {
				value := item.get_value()
				if !has_best || if find_max { less(best, value) } else { less(value, best) } {
					best = value
					has_best = true
				}
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	if has_best {
		next <- of[T](best)
	}
	next.close()
}

// min_ emits the smallest source value according to less.
pub fn min_[T](mut o ObservableImpl[T], less fn (a T, b T) bool, opts ...RxOption) &ObservableImpl[T] {
	option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_extreme_run[T](less, false, src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// max_ emits the largest source value according to less.
pub fn max_[T](mut o ObservableImpl[T], less fn (a T, b T) bool, opts ...RxOption) &ObservableImpl[T] {
	option := parse_options(...opts)
	next := option.build_channel_t[T]()
	src := o.ch
	spawn obs_extreme_run[T](less, true, src, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- average_f64 ---------------------------------------------------------

fn obs_average_f64_run(src chan Item[f64], next chan Item[f64]) {
	mut sum := f64(0)
	mut count := 0
	for {
		mut item := Item[f64]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- from_error[f64](item.err)
				break
			}
			if item.has_value {
				sum += item.get_value()
				count++
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	if count > 0 {
		next <- of[f64](sum / f64(count))
	}
	next.close()
}

// average_f64 computes the average of f64 values emitted by the source.
pub fn (mut o ObservableImpl[f64]) average_f64(opts ...RxOption) &ObservableImpl[f64] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[f64]()
	src := o.ch
	spawn obs_average_f64_run(src, next)
	return &ObservableImpl[f64]{
		ch:     next
		parent: o.parent
	}
}

// ---- delay ----------------------------------------------------------------

struct DelayedItem[T] {
	item    Item[T]
	emit_at u64
}

fn obs_delay_run[T](src chan Item[T], delay_ns u64, next chan Item[T]) {
	defer {
		next.close()
	}
	mut queue := []DelayedItem[T]{}
	mut head := 0
	mut src_done := false
	for !src_done || head < queue.len {
		mut progressed := false
		if !src_done {
			mut item := Item[T]{
				has_value: false
				err:       none
			}
			status := src.try_pop(mut item)
			if status == .success {
				progressed = true
				if item.is_error() {
					next <- item
					return
				}
				if item.has_value {
					if delay_ns == 0 {
						next <- item
					} else {
						queue << DelayedItem[T]{
							item:    item
							emit_at: time.sys_mono_now() + delay_ns
						}
					}
				}
			} else if status == .closed {
				src_done = true
				progressed = true
			}
		}
		if head < queue.len {
			now := time.sys_mono_now()
			for head < queue.len && now >= queue[head].emit_at {
				next <- queue[head].item
				head++
				progressed = true
			}
			if head == queue.len {
				queue.clear()
				head = 0
			} else if head >= 64 && head * 2 >= queue.len {
				queue = queue[head..].clone()
				head = 0
			}
		}
		if !progressed && (!src_done || head < queue.len) {
			time.sleep(poll_sleep)
		}
	}
}

// delay shifts each emitted value forward in time by delay_ms milliseconds.
// Errors are forwarded immediately without waiting for pending delayed values.
pub fn (mut o ObservableImpl[T]) delay(delay_ms int, opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	delay_ns := if delay_ms > 0 { u64(delay_ms) * u64(time.millisecond) } else { u64(0) }
	spawn obs_delay_run[T](o.ch, delay_ns, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: o.parent
	}
}

// ---- sum_f64 -------------------------------------------------------------

fn obs_sum_f64_run(src chan Item[f64], next chan Item[f64]) {
	mut sum := f64(0)
	for {
		mut item := Item[f64]{
			has_value: false
			err:       none
		}
		s := src.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				next <- from_error[f64](item.err)
				break
			}
			if item.has_value {
				sum += item.get_value()
			}
		} else if s == .closed {
			break
		} else {
			time.sleep(poll_sleep)
		}
	}
	next <- of[f64](sum)
	next.close()
}

// sum_f64 computes the sum of f64 values emitted by the source.
pub fn (mut o ObservableImpl[f64]) sum_f64(opts ...RxOption) &ObservableImpl[f64] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[f64]()
	src := o.ch
	spawn obs_sum_f64_run(src, next)
	return &ObservableImpl[f64]{
		ch:     next
		parent: o.parent
	}
}
