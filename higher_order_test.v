import time
import ulises_jeremias.rxv

fn test_switch_latest_cancels_previous_inner_observable() {
	outer_ch := chan rxv.Item[&rxv.ObservableImpl[int]]{}
	inner1_ch := chan rxv.Item[int]{}
	inner2_ch := chan rxv.Item[int]{}
	mut outer := rxv.from_channel[&rxv.ObservableImpl[int]](outer_ch)
	mut switched := rxv.switch_latest[int](mut outer)
	ch := switched.observe()

	outer_ch <- rxv.of[&rxv.ObservableImpl[int]](rxv.from_channel[int](inner1_ch))
	inner1_ch <- rxv.of[int](1)
	got1 := <-ch or { panic('expected 1') }
	assert got1.value == 1

	outer_ch <- rxv.of[&rxv.ObservableImpl[int]](rxv.from_channel[int](inner2_ch))
	outer_ch.close()
	inner2_ch <- rxv.of[int](20)
	got2 := <-ch or { panic('expected 20') }
	assert got2.value == 20

	inner2_ch.close()
	_ := <-ch or {
		inner1_ch.close()
		return
	}
	inner1_ch.close()
	assert false
}

fn test_group_by_partitions_items_by_key() {
	mut source := rxv.just[int](1, 2, 3, 4, 5)
	mut grouped := rxv.group_by_[int, string](mut source, fn (v int) string {
		return if v % 2 == 0 { 'even' } else { 'odd' }
	})
	ch := grouped.observe()
	mut groups := map[string][]int{}
	mut group_chans := map[string]chan rxv.Item[int]{}
	mut outer_done := false
	for !outer_done || group_chans.len > 0 {
		mut progressed := false
		if !outer_done {
			mut g_item := rxv.Item[rxv.GroupedObservable[int, string]]{
				err: none
			}
			s := ch.try_pop(mut g_item)
			if s == .success {
				progressed = true
				assert !g_item.is_error()
				g := g_item.value
				group_chans[g.key] = g.observable.observe()
				groups[g.key] = []int{}
			} else if s == .closed {
				outer_done = true
				progressed = true
			}
		}
		mut finished := []string{}
		for key, gch in group_chans {
			mut v_item := rxv.Item[int]{
				err: none
			}
			s := gch.try_pop(mut v_item)
			if s == .success {
				progressed = true
				assert !v_item.is_error()
				groups[key] << v_item.value
			} else if s == .closed {
				finished << key
				progressed = true
			}
		}
		for key in finished {
			group_chans.delete(key)
		}
		if !progressed && (!outer_done || group_chans.len > 0) {
			time.sleep(10 * time.microsecond)
		}
	}
	assert groups['odd'] == [1, 3, 5]
	assert groups['even'] == [2, 4]
}

fn test_window_splits_stream_into_inner_observables() {
	mut source := rxv.just[int](1, 2, 3, 4, 5)
	mut windowed := source.window(2)
	ch := windowed.observe()
	mut windows := [][]int{}
	for {
		w_item := <-ch or { break }
		assert !w_item.is_error()
		mut vals := []int{}
		wch := w_item.value.observe()
		for {
			v_item := <-wch or { break }
			assert !v_item.is_error()
			vals << v_item.value
		}
		windows << vals
	}
	assert windows == [[1, 2], [3, 4], [5]]
}

fn test_buffer_collects_chunks_and_flushes_remainder() {
	mut source := rxv.just[int](1, 2, 3, 4, 5)
	mut buffered := source.buffer(2)
	ch := buffered.observe()
	mut chunks := [][]int{}
	for {
		item := <-ch or { break }
		assert !item.is_error()
		chunks << item.value
	}
	assert chunks == [[1, 2], [3, 4], [5]]
}

fn test_buffer_forwards_error() {
	mut source := rxv.throw[int](error('buffer failed'))
	mut buffered := source.buffer(2)
	ch := buffered.observe()
	item := <-ch or { panic('expected error') }
	assert item.is_error()
	assert item.err.msg() == 'buffer failed'
	_ := <-ch or { return }
	assert false
}

fn test_buffer_with_time_flushes_items_on_window_and_completion() {
	src_ch := chan rxv.Item[int]{}
	mut source := rxv.from_channel[int](src_ch)
	mut buffered := source.buffer_with_time(30)
	ch := buffered.observe()

	src_ch <- rxv.of[int](1)
	src_ch <- rxv.of[int](2)
	select {
		first := <-ch {
			assert !first.is_error()
			assert first.value == [1, 2]
		}
		2 * time.second {
			assert false, 'timed out waiting for first time buffer'
		}
	}

	src_ch <- rxv.of[int](3)
	src_ch.close()
	second := <-ch or { panic('expected remainder buffer') }
	assert !second.is_error()
	assert second.value == [3]
	_ := <-ch or { return }
	assert false
}
