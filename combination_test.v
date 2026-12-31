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

fn test_zip_pairs_by_index_and_stops_with_shorter_source() {
	mut left := rxv.just[int](1, 2, 3)
	mut right := rxv.just[string]('a', 'b')
	mut zipped := rxv.zip_[int, string](mut left, mut right)
	ch := zipped.observe()
	first := <-ch or { panic('expected first pair') }
	assert first.has_value
	assert first.value.first == 1 && first.value.second == 'a'
	second := <-ch or { panic('expected second pair') }
	assert second.has_value
	assert second.value.first == 2 && second.value.second == 'b'
	_ := <-ch or { return }
	assert false
}

fn test_zip_empty_source_emits_nothing() {
	mut left := rxv.empty[int]()
	mut right := rxv.just[string]('a', 'b')
	mut zipped := rxv.zip_[int, string](mut left, mut right)
	ch := zipped.observe()
	_ := <-ch or { return }
	assert false
}

fn test_zip_forwards_errors() {
	mut left := rxv.throw[int](error('zip failed'))
	mut right := rxv.just[string]('a')
	mut zipped := rxv.zip_[int, string](mut left, mut right)
	ch := zipped.observe()
	item := <-ch or { panic('expected error') }
	assert item.is_error()
	assert item.err.msg() == 'zip failed'
	_ := <-ch or { return }
	assert false
}

fn test_combine_latest_emits_on_each_update_and_retains_closed_value() {
	src1 := chan rxv.Item[int]{}
	src2 := chan rxv.Item[string]{}
	mut o1 := rxv.from_channel[int](src1)
	mut o2 := rxv.from_channel[string](src2)
	mut combined := rxv.combine_latest_[int, string](mut o1, mut o2)
	ch := combined.observe()

	src1 <- rxv.of[int](1)
	src2 <- rxv.of[string]('a')
	p1 := <-ch or { panic('expected first pair') }
	assert p1.value.first == 1 && p1.value.second == 'a'

	src1 <- rxv.of[int](2)
	p2 := <-ch or { panic('expected second pair') }
	assert p2.value.first == 2 && p2.value.second == 'a'

	src1.close()
	src2 <- rxv.of[string]('b')
	p3 := <-ch or { panic('expected third pair') }
	assert p3.value.first == 2 && p3.value.second == 'b'

	src2.close()
	_ := <-ch or { return }
	assert false
}

fn test_combine_latest_empty_source_emits_nothing() {
	mut o1 := rxv.empty[int]()
	mut o2 := rxv.just[string]('a', 'b')
	mut combined := rxv.combine_latest_[int, string](mut o1, mut o2)
	ch := combined.observe()
	_ := <-ch or { return }
	assert false
}

fn test_combine_latest_forwards_error() {
	mut o1 := rxv.throw[int](error('combine failed'))
	mut o2 := rxv.empty[string]()
	mut combined := rxv.combine_latest_[int, string](mut o1, mut o2)
	ch := combined.observe()
	item := <-ch or { panic('expected error') }
	assert item.is_error()
	assert item.err.msg() == 'combine failed'
	_ := <-ch or { return }
	assert false
}

fn test_fork_join_emits_last_values_in_order() {
	o1 := rxv.just[int](1, 2, 3)
	o2 := rxv.just[int](10, 20)
	o3 := rxv.just[int](100)
	mut joined := rxv.fork_join_[int]([o1, o2, o3])
	ch := joined.observe()
	item := <-ch or { panic('expected joined array') }
	assert item.has_value
	assert item.value == [3, 20, 100]
	_ := <-ch or { return }
	assert false
}

fn test_fork_join_empty_source_completes_empty() {
	o1 := rxv.just[int](1, 2)
	o2 := rxv.empty[int]()
	mut joined := rxv.fork_join_[int]([o1, o2])
	ch := joined.observe()
	_ := <-ch or { return }
	assert false
}

fn test_fork_join_no_sources_completes_empty() {
	mut joined := rxv.fork_join_[int]([])
	ch := joined.observe()
	_ := <-ch or { return }
	assert false
}

fn test_fork_join_forwards_error() {
	o1 := rxv.just[int](1, 2)
	o2 := rxv.throw[int](error('fork_join failed'))
	mut joined := rxv.fork_join_[int]([o1, o2])
	ch := joined.observe()
	item := <-ch or { panic('expected error') }
	assert item.is_error()
	assert item.err.msg() == 'fork_join failed'
	_ := <-ch or { return }
	assert false
}

fn test_amb_emits_only_from_winner() {
	c1 := chan rxv.Item[int]{}
	c2 := chan rxv.Item[int]{}
	o1 := rxv.from_channel[int](c1)
	o2 := rxv.from_channel[int](c2)
	mut raced := rxv.amb[int](o1, o2)
	ch := raced.observe()

	c2 <- rxv.of[int](20)
	first := <-ch or { panic('expected winner first item') }
	assert first.value == 20

	c2 <- rxv.of[int](21)
	c2.close()
	second := <-ch or { panic('expected winner second item') }
	assert second.value == 21
	_ := <-ch or {
		c1.close()
		return
	}
	c1.close()
	assert false
}

fn test_amb_all_empty_completes_empty() {
	o1 := rxv.empty[int]()
	o2 := rxv.empty[int]()
	mut raced := rxv.amb[int](o1, o2)
	ch := raced.observe()
	_ := <-ch or { return }
	assert false
}

fn test_amb_forwards_winner_error() {
	o1 := rxv.throw[int](error('amb failed'))
	c2 := chan rxv.Item[int]{}
	o2 := rxv.from_channel[int](c2)
	mut raced := rxv.amb[int](o1, o2)
	ch := raced.observe()
	item := <-ch or { panic('expected error') }
	assert item.is_error()
	assert item.err.msg() == 'amb failed'
	c2.close()
	_ := <-ch or { return }
	assert false
}

fn test_merge_many_interleaves_all_sources() {
	o1 := rxv.just[int](1, 2)
	o2 := rxv.just[int](3, 4)
	o3 := rxv.just[int](5, 6)
	mut merged := rxv.merge_many[int]([o1, o2, o3])
	ch := merged.observe()
	mut results := []int{}
	for {
		item := <-ch or { break }
		assert !item.is_error()
		results << item.value
	}
	results.sort()
	assert results == [1, 2, 3, 4, 5, 6]
}

fn test_merge_many_empty_slice() {
	mut merged := rxv.merge_many[int]([])
	ch := merged.observe()
	_ := <-ch or { return }
	assert false
}

fn test_merge_many_forwards_error() {
	o1 := rxv.throw[int](error('merge_many failed'))
	o2 := rxv.empty[int]()
	mut merged := rxv.merge_many[int]([o1, o2])
	ch := merged.observe()
	item := <-ch or { panic('expected error') }
	assert item.is_error()
	assert item.err.msg() == 'merge_many failed'
	_ := <-ch or { return }
	assert false
}

fn test_merge_all_flattens_observable_of_observables() {
	outer_ch := chan rxv.Item[&rxv.ObservableImpl[int]]{cap: 3}
	outer_ch <- rxv.of[&rxv.ObservableImpl[int]](rxv.just[int](1, 2))
	outer_ch <- rxv.of[&rxv.ObservableImpl[int]](rxv.just[int](3, 4))
	outer_ch <- rxv.of[&rxv.ObservableImpl[int]](rxv.empty[int]())
	outer_ch.close()
	mut outer := rxv.from_channel[&rxv.ObservableImpl[int]](outer_ch)
	mut flattened := rxv.merge_all[int](mut outer)
	ch := flattened.observe()
	mut results := []int{}
	for {
		item := <-ch or { break }
		assert !item.is_error()
		results << item.value
	}
	results.sort()
	assert results == [1, 2, 3, 4]
}

fn test_merge_map_merges_inner_observables_concurrently() {
	first_ch := chan rxv.Item[int]{}
	second_ch := chan rxv.Item[int]{}
	mut source := rxv.just[int](1, 2)
	mut mapped := rxv.merge_map_[int, int](mut source, fn [first_ch, second_ch] (v int) &rxv.ObservableImpl[int] {
		return if v == 1 {
			rxv.from_channel[int](first_ch)
		} else {
			rxv.from_channel[int](second_ch)
		}
	})
	ch := mapped.observe()

	// Send from the second inner observable before the first completes to prove concurrency.
	second_ch <- rxv.of[int](20)
	first_got := <-ch or { panic('expected item from second inner observable') }
	assert first_got.value == 20

	first_ch <- rxv.of[int](10)
	second_got := <-ch or { panic('expected item from first inner observable') }
	assert second_got.value == 10

	first_ch.close()
	second_ch.close()
	_ := <-ch or { return }
	assert false
}

fn test_merge_map_forwards_source_error() {
	mut source := rxv.throw[int](error('merge_map failed'))
	mut mapped := rxv.merge_map_[int, int](mut source, fn (v int) &rxv.ObservableImpl[int] {
		return rxv.just[int](v)
	})
	ch := mapped.observe()
	item := <-ch or { panic('expected error') }
	assert item.is_error()
	assert item.err.msg() == 'merge_map failed'
	_ := <-ch or { return }
	assert false
}
