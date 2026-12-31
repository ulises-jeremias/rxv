module rxv

import context
import sync

const default_subject_buffer = 64

fn subject_buffer_cap(opts ...RxOption) int {
	option := parse_options(...opts)
	return if option.buffer_size > 0 { option.buffer_size } else { default_subject_buffer }
}

// PublishSubject multicasts only items emitted after a subscriber subscribes.
@[heap]
pub struct PublishSubject[T] {
mut:
	mu          sync.Mutex
	subscribers []chan Item[T]
	closed      bool
	err         IError = none
	default_cap int
}

// new_publish_subject creates a PublishSubject.
pub fn new_publish_subject[T](opts ...RxOption) &PublishSubject[T] {
	return &PublishSubject[T]{
		err:         none
		default_cap: subject_buffer_cap(...opts)
	}
}

// observe registers a new subscriber channel receiving future emissions.
pub fn (mut s PublishSubject[T]) observe(opts ...RxOption) chan Item[T] {
	option := parse_options(...opts)
	cap_size := if option.buffer_size > 0 { option.buffer_size } else { s.default_cap }
	ch := chan Item[T]{cap: cap_size}
	s.mu.lock()
	if s.closed {
		if s.err !is none {
			ch <- from_error[T](s.err)
		}
		ch.close()
	} else {
		s.subscribers << ch
	}
	s.mu.unlock()
	return ch
}

// as_observable returns an ObservableImpl backed by a new subscription.
pub fn (mut s PublishSubject[T]) as_observable(opts ...RxOption) &ObservableImpl[T] {
	return &ObservableImpl[T]{
		ch:     s.observe(...opts)
		parent: context.background()
	}
}

// on_next emits value to all current subscribers.
pub fn (mut s PublishSubject[T]) on_next(value T) {
	item := of[T](value)
	s.mu.lock()
	if s.closed {
		s.mu.unlock()
		return
	}
	for ch in s.subscribers {
		ch <- item
	}
	s.mu.unlock()
}

// on_error terminates the subject with err and notifies all subscribers.
pub fn (mut s PublishSubject[T]) on_error(err IError) {
	s.mu.lock()
	if s.closed {
		s.mu.unlock()
		return
	}
	s.closed = true
	s.err = err
	err_item := from_error[T](err)
	for ch in s.subscribers {
		ch <- err_item
		ch.close()
	}
	s.subscribers.clear()
	s.mu.unlock()
}

// on_complete completes the subject and closes all subscriber channels.
pub fn (mut s PublishSubject[T]) on_complete() {
	s.mu.lock()
	if s.closed {
		s.mu.unlock()
		return
	}
	s.closed = true
	for ch in s.subscribers {
		ch.close()
	}
	s.subscribers.clear()
	s.mu.unlock()
}

// BehaviorSubject emits its most recent value (or initial value) to new subscribers.
@[heap]
pub struct BehaviorSubject[T] {
mut:
	mu          sync.Mutex
	current     T
	subscribers []chan Item[T]
	closed      bool
	err         IError = none
	default_cap int
}

// new_behavior_subject creates a BehaviorSubject seeded with initial.
pub fn new_behavior_subject[T](initial T, opts ...RxOption) &BehaviorSubject[T] {
	return &BehaviorSubject[T]{
		current:     initial
		err:         none
		default_cap: subject_buffer_cap(...opts)
	}
}

// value returns the subject's current value.
pub fn (mut s BehaviorSubject[T]) value() T {
	s.mu.lock()
	val := s.current
	s.mu.unlock()
	return val
}

// observe registers a new subscriber and immediately emits the current value if active.
pub fn (mut s BehaviorSubject[T]) observe(opts ...RxOption) chan Item[T] {
	option := parse_options(...opts)
	cap_size := if option.buffer_size > 0 { option.buffer_size } else { s.default_cap }
	ch := chan Item[T]{cap: if cap_size > 0 { cap_size } else { 1 }}
	s.mu.lock()
	if s.closed {
		if s.err !is none {
			ch <- from_error[T](s.err)
		}
		ch.close()
	} else {
		ch <- of[T](s.current)
		s.subscribers << ch
	}
	s.mu.unlock()
	return ch
}

// as_observable returns an ObservableImpl backed by a new subscription.
pub fn (mut s BehaviorSubject[T]) as_observable(opts ...RxOption) &ObservableImpl[T] {
	return &ObservableImpl[T]{
		ch:     s.observe(...opts)
		parent: context.background()
	}
}

// on_next updates the current value and emits it to all subscribers.
pub fn (mut s BehaviorSubject[T]) on_next(value T) {
	item := of[T](value)
	s.mu.lock()
	if s.closed {
		s.mu.unlock()
		return
	}
	s.current = value
	for ch in s.subscribers {
		ch <- item
	}
	s.mu.unlock()
}

// on_error terminates the subject with err and notifies all subscribers.
pub fn (mut s BehaviorSubject[T]) on_error(err IError) {
	s.mu.lock()
	if s.closed {
		s.mu.unlock()
		return
	}
	s.closed = true
	s.err = err
	err_item := from_error[T](err)
	for ch in s.subscribers {
		ch <- err_item
		ch.close()
	}
	s.subscribers.clear()
	s.mu.unlock()
}

// on_complete completes the subject and closes all subscriber channels.
pub fn (mut s BehaviorSubject[T]) on_complete() {
	s.mu.lock()
	if s.closed {
		s.mu.unlock()
		return
	}
	s.closed = true
	for ch in s.subscribers {
		ch.close()
	}
	s.subscribers.clear()
	s.mu.unlock()
}

// ReplaySubject replays the last N items (or all items if buffer_size <= 0) to new subscribers.
@[heap]
pub struct ReplaySubject[T] {
mut:
	mu          sync.Mutex
	max_buffer  int
	history     []T
	subscribers []chan Item[T]
	closed      bool
	err         IError = none
	default_cap int
}

// new_replay_subject creates a ReplaySubject retaining up to buffer_size items (0 = unbounded).
pub fn new_replay_subject[T](buffer_size int, opts ...RxOption) &ReplaySubject[T] {
	return &ReplaySubject[T]{
		max_buffer:  buffer_size
		err:         none
		default_cap: subject_buffer_cap(...opts)
	}
}

// observe registers a new subscriber and replays buffered history before future emissions.
pub fn (mut s ReplaySubject[T]) observe(opts ...RxOption) chan Item[T] {
	option := parse_options(...opts)
	base_cap := if option.buffer_size > 0 { option.buffer_size } else { s.default_cap }
	s.mu.lock()
	min_cap := s.history.len + 1
	cap_size := if base_cap > min_cap { base_cap } else { min_cap }
	ch := chan Item[T]{cap: cap_size}
	for v in s.history {
		ch <- of[T](v)
	}
	if s.closed {
		if s.err !is none {
			ch <- from_error[T](s.err)
		}
		ch.close()
	} else {
		s.subscribers << ch
	}
	s.mu.unlock()
	return ch
}

// as_observable returns an ObservableImpl backed by a new subscription.
pub fn (mut s ReplaySubject[T]) as_observable(opts ...RxOption) &ObservableImpl[T] {
	return &ObservableImpl[T]{
		ch:     s.observe(...opts)
		parent: context.background()
	}
}

// on_next records value in history and emits it to all subscribers.
pub fn (mut s ReplaySubject[T]) on_next(value T) {
	item := of[T](value)
	s.mu.lock()
	if s.closed {
		s.mu.unlock()
		return
	}
	s.history << value
	if s.max_buffer > 0 && s.history.len > s.max_buffer {
		s.history.delete(0)
	}
	for ch in s.subscribers {
		ch <- item
	}
	s.mu.unlock()
}

// on_error terminates the subject with err and notifies all subscribers.
pub fn (mut s ReplaySubject[T]) on_error(err IError) {
	s.mu.lock()
	if s.closed {
		s.mu.unlock()
		return
	}
	s.closed = true
	s.err = err
	err_item := from_error[T](err)
	for ch in s.subscribers {
		ch <- err_item
		ch.close()
	}
	s.subscribers.clear()
	s.mu.unlock()
}

// on_complete completes the subject and closes all subscriber channels.
pub fn (mut s ReplaySubject[T]) on_complete() {
	s.mu.lock()
	if s.closed {
		s.mu.unlock()
		return
	}
	s.closed = true
	for ch in s.subscribers {
		ch.close()
	}
	s.subscribers.clear()
	s.mu.unlock()
}

// AsyncSubject emits only its last value upon completion.
@[heap]
pub struct AsyncSubject[T] {
mut:
	mu          sync.Mutex
	has_last    bool
	last        T
	subscribers []chan Item[T]
	closed      bool
	err         IError = none
	default_cap int
}

// new_async_subject creates an AsyncSubject.
pub fn new_async_subject[T](opts ...RxOption) &AsyncSubject[T] {
	return &AsyncSubject[T]{
		err:         none
		default_cap: subject_buffer_cap(...opts)
	}
}

// observe registers a new subscriber receiving the last value once completed.
pub fn (mut s AsyncSubject[T]) observe(opts ...RxOption) chan Item[T] {
	option := parse_options(...opts)
	base_cap := if option.buffer_size > 0 { option.buffer_size } else { s.default_cap }
	ch := chan Item[T]{cap: if base_cap > 0 { base_cap } else { 1 }}
	s.mu.lock()
	if s.closed {
		if s.err !is none {
			ch <- from_error[T](s.err)
		} else if s.has_last {
			ch <- of[T](s.last)
		}
		ch.close()
	} else {
		s.subscribers << ch
	}
	s.mu.unlock()
	return ch
}

// as_observable returns an ObservableImpl backed by a new subscription.
pub fn (mut s AsyncSubject[T]) as_observable(opts ...RxOption) &ObservableImpl[T] {
	return &ObservableImpl[T]{
		ch:     s.observe(...opts)
		parent: context.background()
	}
}

// on_next records the latest value without emitting it until on_complete.
pub fn (mut s AsyncSubject[T]) on_next(value T) {
	s.mu.lock()
	if s.closed {
		s.mu.unlock()
		return
	}
	s.last = value
	s.has_last = true
	s.mu.unlock()
}

// on_error terminates the subject with err without emitting any value.
pub fn (mut s AsyncSubject[T]) on_error(err IError) {
	s.mu.lock()
	if s.closed {
		s.mu.unlock()
		return
	}
	s.closed = true
	s.err = err
	err_item := from_error[T](err)
	for ch in s.subscribers {
		ch <- err_item
		ch.close()
	}
	s.subscribers.clear()
	s.mu.unlock()
}

// on_complete emits the last recorded value (if any) and closes all subscribers.
pub fn (mut s AsyncSubject[T]) on_complete() {
	s.mu.lock()
	if s.closed {
		s.mu.unlock()
		return
	}
	s.closed = true
	for ch in s.subscribers {
		if s.has_last {
			ch <- of[T](s.last)
		}
		ch.close()
	}
	s.subscribers.clear()
	s.mu.unlock()
}
