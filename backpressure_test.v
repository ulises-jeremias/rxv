import context
import time
import ulises_jeremias.rxv

fn test_on_backpressure_block_delivers_all_items_and_cancels() {
	mut source := rxv.just[int](1, 2, 3, 4)
	mut paced := source.on_backpressure_block(1)
	ch := paced.observe()
	mut values := []int{}
	for {
		item := <-ch or { break }
		assert !item.is_error()
		values << item.value
	}
	assert values == [1, 2, 3, 4]

	mut bg := context.background()
	mut ctx, cancel := context.with_cancel(mut bg)
	src_ch := chan rxv.Item[int]{}
	mut live := rxv.from_channel[int](src_ch)
	mut cancellable := live.on_backpressure_block(0, rxv.with_context(ctx))
	cch := cancellable.observe()
	cancel()
	select {
		_ := <-cch {
			// closed cleanly on cancel
		}
		1 * time.second {
			assert false, 'expected cancellation to close output channel'
		}
	}
	src_ch.close()
}

fn test_on_backpressure_drop_drops_when_buffer_full() {
	src_ch := chan rxv.Item[int]{cap: 5}
	src_ch <- rxv.of[int](1)
	src_ch <- rxv.of[int](2)
	src_ch <- rxv.of[int](3)
	src_ch <- rxv.of[int](4)
	src_ch <- rxv.of[int](5)
	src_ch.close()
	mut source := rxv.from_channel[int](src_ch)
	mut dropped := source.on_backpressure_drop(2)
	time.sleep(20 * time.millisecond)
	ch := dropped.observe()
	mut values := []int{}
	for {
		item := <-ch or { break }
		assert !item.is_error()
		values << item.value
	}
	assert values.len <= 2
	assert values.len >= 1
}

fn test_on_backpressure_buffer_unbounded_and_overflow() {
	mut source := rxv.just[int](1, 2, 3, 4, 5)
	mut buffered := source.on_backpressure_buffer(0)
	ch := buffered.observe()
	mut values := []int{}
	for {
		item := <-ch or { break }
		assert !item.is_error()
		values << item.value
	}
	assert values == [1, 2, 3, 4, 5]

	src_ch := chan rxv.Item[int]{cap: 5}
	for i in 1 .. 6 {
		src_ch <- rxv.of[int](i)
	}
	src_ch.close()
	mut fast := rxv.from_channel[int](src_ch)
	mut bounded := fast.on_backpressure_buffer(2)
	time.sleep(20 * time.millisecond)
	bch := bounded.observe()
	mut saw_error := false
	for {
		item := <-bch or { break }
		if item.is_error() {
			assert item.err.msg() == 'backpressure buffer overflow'
			saw_error = true
			break
		}
	}
	assert saw_error
}
