import ulises_jeremias.rxv

fn collect_all[T](ch chan rxv.Item[T]) []T {
	mut values := []T{}
	for {
		item := <-ch or { break }
		assert !item.is_error()
		values << item.value
	}
	return values
}

fn test_publish_subject_multicasts_only_future_items() {
	mut subj := rxv.new_publish_subject[int]()
	subj.on_next(0)
	sub1 := subj.observe()
	subj.on_next(1)
	sub2 := subj.observe()
	subj.on_next(2)
	subj.on_complete()

	assert collect_all[int](sub1) == [1, 2]
	assert collect_all[int](sub2) == [2]

	late := subj.observe()
	assert collect_all[int](late) == []
}

fn test_publish_subject_forwards_errors_including_late_subscriber() {
	mut subj := rxv.new_publish_subject[int]()
	sub := subj.observe()
	subj.on_error(error('boom'))
	item := <-sub or { panic('expected error') }
	assert item.is_error()
	assert item.err.msg() == 'boom'

	late := subj.observe()
	late_item := <-late or { panic('expected late error') }
	assert late_item.is_error()
	assert late_item.err.msg() == 'boom'
}

fn test_behavior_subject_emits_initial_and_latest_value() {
	mut subj := rxv.new_behavior_subject[int](10)
	assert subj.value() == 10
	sub1 := subj.observe()
	subj.on_next(20)
	assert subj.value() == 20
	sub2 := subj.observe()
	subj.on_next(30)
	subj.on_complete()

	assert collect_all[int](sub1) == [10, 20, 30]
	assert collect_all[int](sub2) == [20, 30]

	late := subj.observe()
	assert collect_all[int](late) == []
}

fn test_replay_subject_bounded_and_unbounded() {
	mut bounded := rxv.new_replay_subject[int](2)
	bounded.on_next(1)
	bounded.on_next(2)
	bounded.on_next(3)
	sub1 := bounded.observe()
	bounded.on_next(4)
	bounded.on_complete()
	assert collect_all[int](sub1) == [2, 3, 4]

	late_bounded := bounded.observe()
	assert collect_all[int](late_bounded) == [3, 4]

	mut unbounded := rxv.new_replay_subject[string](0)
	unbounded.on_next('a')
	unbounded.on_next('b')
	unbounded.on_next('c')
	unbounded.on_complete()
	assert collect_all[string](unbounded.observe()) == ['a', 'b', 'c']
}

fn test_async_subject_emits_only_last_value_on_complete() {
	mut subj := rxv.new_async_subject[int]()
	sub := subj.observe()
	subj.on_next(1)
	subj.on_next(2)
	subj.on_next(3)
	subj.on_complete()
	assert collect_all[int](sub) == [3]

	late := subj.observe()
	assert collect_all[int](late) == [3]
}

fn test_async_subject_error_emits_no_value() {
	mut subj := rxv.new_async_subject[int]()
	sub := subj.observe()
	subj.on_next(1)
	subj.on_error(error('async failed'))
	item := <-sub or { panic('expected error') }
	assert item.is_error()
	assert item.err.msg() == 'async failed'
}
