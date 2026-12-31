module rxv

import time

fn catch_error_fallback(_err IError) &ObservableImpl[int] {
	return just[int](7, 8)
}

fn test_catch_error_switches_to_fallback() {
	mut source := throw[int](error('source failed'))
	mut result := catch_error_[int](mut source, catch_error_fallback)
	assert collect_error_handling_values(mut result) == [7, 8]
}

fn test_catch_error_preserves_successful_values() {
	mut source := just[int](1, 2)
	mut result := catch_error_[int](mut source, catch_error_fallback)
	assert collect_error_handling_values(mut result) == [1, 2]
}

fn collect_error_handling_values(mut source &ObservableImpl[int]) []int {
	ch := source.observe()
	mut values := []int{}
	for {
		mut item := Item[int]{
			has_value: false
			err:       none
		}
		s := ch.try_pop(mut item)
		if s == .success {
			assert !item.is_error()
			values << item.get_value()
		} else if s == .closed {
			return values
		} else {
			time.sleep(poll_sleep)
		}
	}
}

fn collect_error_handling_error(mut source &ObservableImpl[int]) ([]int, string) {
	ch := source.observe()
	mut values := []int{}
	for {
		mut item := Item[int]{
			has_value: false
			err:       none
		}
		s := ch.try_pop(mut item)
		if s == .success {
			if item.is_error() {
				return values, item.err.msg()
			}
			values << item.get_value()
		} else if s == .closed {
			return values, ''
		} else {
			time.sleep(poll_sleep)
		}
	}
}

fn test_retry_succeeds_after_transient_errors() {
	failures := chan bool{cap: 3}
	failures <- true
	failures <- true
	failures.close()
	mut result := retry_[int](fn [failures] () &ObservableImpl[int] {
		mut should_fail := false
		if failures.try_pop(mut should_fail) == .success && should_fail {
			return throw[int](error('transient'))
		}
		return just[int](42)
	}, 2)
	assert collect_error_handling_values(mut result) == [42]
}

fn test_retry_exhausts_max_retries_and_emits_error() {
	attempts := chan int{cap: 5}
	mut result := retry_[int](fn [attempts] () &ObservableImpl[int] {
		attempts <- 1
		return throw[int](error('permanent'))
	}, 2)
	values, err_msg := collect_error_handling_error(mut result)
	assert values == []
	assert err_msg == 'permanent'
	assert attempts.len == 3
}

fn test_retry_zero_retries_attempts_once() {
	attempts := chan int{cap: 3}
	mut result := retry_[int](fn [attempts] () &ObservableImpl[int] {
		attempts <- 1
		return throw[int](error('once'))
	}, 0)
	_, err_msg := collect_error_handling_error(mut result)
	assert err_msg == 'once'
	assert attempts.len == 1
}

fn test_retry_when_retries_on_notifier_value_and_succeeds() {
	failures := chan bool{cap: 2}
	failures <- true
	failures.close()
	mut result := retry_when_[int, int](fn [failures] () &ObservableImpl[int] {
		mut should_fail := false
		if failures.try_pop(mut should_fail) == .success && should_fail {
			return throw[int](error('retryable'))
		}
		return just[int](99)
	}, fn (_err IError) &ObservableImpl[int] {
		return just[int](1)
	})
	assert collect_error_handling_values(mut result) == [99]
}

fn test_retry_when_completes_when_notifier_completes_empty() {
	attempts := chan int{cap: 3}
	mut result := retry_when_[int, int](fn [attempts] () &ObservableImpl[int] {
		attempts <- 1
		return throw[int](error('stop'))
	}, fn (_err IError) &ObservableImpl[int] {
		return empty[int]()
	})
	values, err_msg := collect_error_handling_error(mut result)
	assert values == []
	assert err_msg == ''
	assert attempts.len == 1
}

fn test_retry_when_forwards_notifier_error() {
	mut result := retry_when_[int, int](fn () &ObservableImpl[int] {
		return throw[int](error('source failed'))
	}, fn (_err IError) &ObservableImpl[int] {
		return throw[int](error('notifier failed'))
	})
	values, err_msg := collect_error_handling_error(mut result)
	assert values == []
	assert err_msg == 'notifier failed'
}
