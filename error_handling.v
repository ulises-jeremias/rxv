module rxv

import context
import time

fn obs_retry_run[T](factory fn () &ObservableImpl[T], max_retries int, next chan Item[T]) {
	defer {
		next.close()
	}
	limit := if max_retries > 0 { max_retries } else { 0 }
	mut attempts := 0
	for {
		mut obs := factory()
		src := obs.observe()
		mut retried := false
		for {
			mut item := Item[T]{
				has_value: false
				err:       none
			}
			status := src.try_pop(mut item)
			if status == .success {
				if item.is_error() {
					if attempts < limit {
						attempts++
						retried = true
						break
					}
					next <- item
					return
				}
				if item.has_value {
					next <- item
				}
			} else if status == .closed {
				return
			} else {
				time.sleep(poll_sleep)
			}
		}
		if !retried {
			return
		}
	}
}

// retry_ resubscribes to the observable produced by factory on error, up to max_retries times.
// Negative max_retries values are treated as 0.
pub fn retry_[T](factory fn () &ObservableImpl[T], max_retries int, opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	spawn obs_retry_run[T](factory, max_retries, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: context.background()
	}
}

fn obs_retry_when_run[T, U](factory fn () &ObservableImpl[T], notifier fn (IError) &ObservableImpl[U], next chan Item[T]) {
	defer {
		next.close()
	}
	for {
		mut obs := factory()
		src := obs.observe()
		mut should_retry := false
		for {
			mut item := Item[T]{
				has_value: false
				err:       none
			}
			status := src.try_pop(mut item)
			if status == .success {
				if item.is_error() {
					mut signal_obs := notifier(item.err)
					signal_ch := signal_obs.observe()
					for {
						mut sig := Item[U]{
							has_value: false
							err:       none
						}
						sig_status := signal_ch.try_pop(mut sig)
						if sig_status == .success {
							if sig.is_error() {
								next <- from_error[T](sig.err)
								return
							}
							if sig.has_value {
								should_retry = true
								break
							}
						} else if sig_status == .closed {
							return
						} else {
							time.sleep(poll_sleep)
						}
					}
					break
				}
				if item.has_value {
					next <- item
				}
			} else if status == .closed {
				return
			} else {
				time.sleep(poll_sleep)
			}
		}
		if !should_retry {
			return
		}
	}
}

// retry_when_ resubscribes to factory when the notifier emits a value for the source error.
// If the notifier completes without emitting a value, the output completes cleanly.
// If the notifier emits an error, that error terminates the output.
pub fn retry_when_[T, U](factory fn () &ObservableImpl[T], notifier fn (IError) &ObservableImpl[U], opts ...RxOption) &ObservableImpl[T] {
	mut option := parse_options(...opts)
	next := option.build_channel_t[T]()
	spawn obs_retry_when_run[T, U](factory, notifier, next)
	return &ObservableImpl[T]{
		ch:     next
		parent: context.background()
	}
}
