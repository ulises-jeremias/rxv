import time
import ulises_jeremias.rxv

fn test_merge() {
	mut obs1 := rxv.just[int](1, 2)
	mut obs2 := rxv.just[int](3, 4)
	mut merged := rxv.merge[int](mut obs1, mut obs2)
	ch := merged.observe()
	mut results := []int{}
	for {
		mut item := rxv.Item[int]{
			has_value: false
			err:       none
		}
		s := ch.try_pop(mut item)
		if s == .success {
			if item.has_value {
				results << item.get_value()
			}
		} else if s == .closed {
			break
		}
	}
	results.sort()
	assert results == [1, 2, 3, 4]
}

fn test_concat() {
	obs1 := rxv.just[int](1, 2)
	obs2 := rxv.just[int](3, 4)
	mut concatted := rxv.concat[int]([obs1, obs2])
	ch := concatted.observe()
	mut results := []int{}
	for {
		mut item := rxv.Item[int]{
			has_value: false
			err:       none
		}
		s := ch.try_pop(mut item)
		if s == .success {
			if item.has_value {
				results << item.get_value()
			}
		} else if s == .closed {
			break
		}
	}
	assert results == [1, 2, 3, 4]
}

fn test_pairwise_overlaps_and_keeps_zero_values() {
	mut input := rxv.just[int](0, 2, 3)
	mut paired := input.pairwise()
	ch := paired.observe()
	first := <-ch or { panic('expected first pair') }
	assert first.value.first == 0 && first.value.second == 2
	second := <-ch or { panic('expected second pair') }
	assert second.value.first == 2 && second.value.second == 3
	_ := <-ch or { return }
	assert false
}

fn test_pairwise_single_value_has_no_pair() {
	mut input := rxv.just[int](7)
	mut paired := input.pairwise()
	ch := paired.observe()
	_ := <-ch or { return }
	assert false
}

fn test_pairwise_forwards_errors() {
	mut input := rxv.throw[int](error('failed'))
	mut paired := input.pairwise()
	ch := paired.observe()
	item := <-ch or { panic('expected error') }
	assert item.is_error()
	assert item.err.msg() == 'failed'
	_ := <-ch or { return }
	assert false
}

fn test_with_latest_from_only_the_source_emits() {
	source := chan rxv.Item[int]{}
	updates := chan rxv.Item[string]{}
	mut input := rxv.from_channel[int](source)
	mut other := rxv.from_channel[string](updates)
	mut paired := rxv.with_latest_from_[int, string](mut input, mut other)
	ch := paired.observe()
	source <- rxv.of[int](1)
	updates <- rxv.of[string]('old')
	updates <- rxv.of[string]('new')
	source <- rxv.of[int](2)
	first := <-ch or { panic('expected first pair') }
	assert first.value.first == 2 && first.value.second == 'new'
	updates.close()
	source <- rxv.of[int](3)
	source.close()
	second := <-ch or { panic('expected second pair') }
	assert second.value.first == 3 && second.value.second == 'new'
	_ := <-ch or { return }
	assert false
}

fn test_with_latest_from_empty_secondary_emits_nothing() {
	mut input := rxv.just[int](1, 2)
	mut other := rxv.empty[string]()
	mut paired := rxv.with_latest_from_[int, string](mut input, mut other)
	ch := paired.observe()
	_ := <-ch or { return }
	assert false
}

fn test_with_latest_from_uses_the_last_buffered_update() {
	updates := chan rxv.Item[int]{cap: 2}
	updates <- rxv.of[int](8)
	updates <- rxv.of[int](0)
	updates.close()
	mut input := rxv.just[int](1)
	mut other := rxv.from_channel[int](updates)
	mut paired := rxv.with_latest_from_[int, int](mut input, mut other, rxv.with_buffer_size(1))
	ch := paired.observe()
	item := <-ch or { panic('expected pair') }
	assert item.has_value
	assert item.value.first == 1 && item.value.second == 0
	_ := <-ch or { return }
	assert false
}

fn test_with_latest_from_forwards_source_error_before_an_update() {
	mut input := rxv.throw[int](error('source failed'))
	mut other := rxv.empty[string]()
	mut paired := rxv.with_latest_from_[int, string](mut input, mut other)
	ch := paired.observe()
	item := <-ch or { panic('expected error') }
	assert item.is_error()
	assert item.err.msg() == 'source failed'
	_ := <-ch or { return }
	assert false
}

fn test_with_latest_from_forwards_secondary_error() {
	source := chan rxv.Item[int]{}
	mut input := rxv.from_channel[int](source)
	mut other := rxv.throw[string](error('update failed'))
	mut paired := rxv.with_latest_from_[int, string](mut input, mut other)
	ch := paired.observe()
	item := <-ch or { panic('expected error') }
	assert item.is_error()
	assert item.err.msg() == 'update failed'
	source.close()
	_ := <-ch or { return }
	assert false
}

fn test_with_latest_from_picks_up_each_update_before_the_source_value() {
	source := chan rxv.Item[int]{cap: 1}
	updates := chan rxv.Item[int]{cap: 1}
	mut input := rxv.from_channel[int](source)
	mut other := rxv.from_channel[int](updates)
	mut paired := rxv.with_latest_from_[int, int](mut input, mut other)
	ch := paired.observe()
	for n in 0 .. 50 {
		updates <- rxv.of[int](n)
		source <- rxv.of[int](n)
		select {
			pair := <-ch {
				assert pair.has_value
				assert pair.value.first == n
				assert pair.value.second == n
			}
			2 * time.second {
				assert false, 'source item was dropped'
			}
		}
	}
	source.close()
	updates.close()
}
