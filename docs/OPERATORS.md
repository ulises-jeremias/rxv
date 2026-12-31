# RxV Operator Reference

Complete list of operators grouped by category, with examples.

---

## Creating Observables

### `just[T]`

Emits each argument, then completes.

```v ignore
mut obs := rxv.just[int](1, 2, 3)
```

### `from_slice[T]`

Emits each element of a slice, then completes.

```v ignore
mut obs := rxv.from_slice[string](['a', 'b', 'c'])
```

### `range`

Emits integers from `start` to `start + count - 1`.

```v ignore
mut obs := rxv.range(0, 5) // 0, 1, 2, 3, 4
```

### `repeat[T]`

Emits the same value `count` times.

```v ignore
mut obs := rxv.repeat[string]('ping', 3)
```

### `empty[T]`

Completes immediately without emitting.

```v ignore
mut obs := rxv.empty[int]()
```

### `throw[T]`

Emits an error immediately.

```v ignore
mut obs := rxv.throw[int](error('something went wrong'))
```

### `create[T]`

Creates an observable from a producer function.

```v ignore
mut obs := rxv.create[int](fn (mut ctx context.Context, ch chan rxv.Item[int]) {
	ch <- rxv.of[int](42)
})
```

### `interval`

Emits sequential integers every `period_ms` milliseconds.
Never completes on its own — use `.take()` to limit.

```v ignore
mut obs := rxv.interval(100).take(5) // 0, 1, 2, 3, 4
```

### `timer`

Emits `0` once after `delay_ms` milliseconds.

```v ignore
mut obs := rxv.timer(500) // emits 0 after 500ms
```

### `from_channel[T]`

Wraps an existing `chan Item[T]` as an observable.

```v ignore
ch := chan rxv.Item[int]{cap: 2}
ch <- rxv.of[int](1)
ch <- rxv.of[int](2)
ch.close()
mut obs := rxv.from_channel[int](ch)
```

### `defer_[T]`

Invokes `factory` inside a worker goroutine and forwards its emissions.

```v ignore
mut obs := rxv.defer_[int](fn () &rxv.ObservableImpl[int] {
	return rxv.just[int](1, 2, 3)
})
```

---

## Filtering Operators

### `.filter`

```v ignore
mut even := rxv.just[int](1, 2, 3, 4).filter(fn (v int) bool {
	return v % 2 == 0
})
// emits: 2, 4
```

### `.take`

```v ignore
mut first3 := rxv.range(0, 100).take(3)
// emits: 0, 1, 2
```

### `.take_while` and `take_until[T, U]`

`take_while` emits while the predicate returns true. `take_until` emits until a
notifier observable emits any item.

```v ignore
mut obs := rxv.just[int](1, 2, 5, 1).take_while(fn (v int) bool {
	return v < 5
})
// emits: 1, 2
```

```v ignore
mut source := rxv.interval(20)
mut stop := rxv.timer(50)
mut limited := rxv.take_until[int, int](mut source, mut stop)
```

### `.skip_while` and `skip_until[T, U]`

`skip_while` drops items while the predicate returns true. `skip_until` drops
items until a notifier observable emits any item.

```v ignore
mut obs := rxv.just[int](1, 2, 5, 1).skip_while(fn (v int) bool {
	return v < 5
})
// emits: 5, 1
```

```v ignore
mut source := rxv.interval(20)
mut start := rxv.timer(50)
mut gated := rxv.skip_until[int, int](mut source, mut start)
```

### `.first`

```v ignore
mut f := rxv.just[int](10, 20, 30).first()
// emits: 10
```

### `.last`

```v ignore
mut l := rxv.just[int](10, 20, 30).last()
// emits: 30
```

### `.skip(n)`

Suppresses the first `n` items emitted by the source.

```v ignore
mut obs := rxv.just[int](1, 2, 3, 4, 5).skip(2)
// emits: 3, 4, 5
```

### `.take_last(n)`

Emits only the last `n` items from the source.

```v ignore
mut obs := rxv.just[int](1, 2, 3, 4, 5).take_last(2)
// emits: 4, 5
```

### `.distinct`

Suppresses all items already seen.

```v ignore
mut d := rxv.just[int](1, 2, 2, 3, 1).distinct()
// emits: 1, 2, 3
```

### `.distinct_until_changed`

Suppresses consecutive duplicate items only.

```v ignore
mut d := rxv.just[int](1, 1, 2, 3, 3, 1).distinct_until_changed()
// emits: 1, 2, 3, 1
```

### `.contains(predicate)`

Returns true if any item satisfies the predicate.

```v ignore
mut obs := rxv.just[int](1, 2, 3, 4, 5).contains(fn (v int) bool { return v == 3 })
// emits: true
```

### `.is_empty()`

Returns true if the source completes without emitting any item.

```v ignore
mut obs := rxv.empty[int]().is_empty()
// emits: true
```

### `.element_at(index)`

Returns the item at the specified index or completes without value if out of bounds.

```v ignore
mut obs := rxv.just[int](10, 20, 30).element_at(1)
// emits: 20
```

### `.all(predicate)`

Returns true if all items satisfy the predicate.

```v ignore
mut obs := rxv.just[int](2, 4, 6).all(fn (v int) bool { return v % 2 == 0 })
// emits: true
```

### `.any(predicate)`

Returns true if at least one item satisfies the predicate.

```v ignore
mut obs := rxv.just[int](1, 3, 5, 6).any(fn (v int) bool { return v % 2 == 0 })
// emits: true
```

### `.find(predicate)`

Returns the first item that satisfies the predicate, or completes without value if none match.

```v ignore
mut obs := rxv.just[int](1, 3, 5, 6, 8).find(fn (v int) bool { return v % 2 == 0 })
// emits: 6
```

### `debounce(delay_ms)`

Emits an item only after the specified delay has passed without any other item being emitted.

```v ignore
mut obs := rxv.just[string]('a', 'b', 'c')
mut debounced := rxv.debounce_[string](mut obs, 100)
// 'c' arrives after 100ms silence
```

### `sample(period_ms)`

Emits the most recent item at the specified periodic interval.

```v ignore
mut obs := rxv.just[int](1, 2, 3)
mut sampled := rxv.sample[int](mut obs, 50)
// emits: the last item seen at each 50ms interval
```

### `throttle_first(delay_ms)`

Emits the first item, then ignores subsequent items until the delay expires.

```v ignore
mut obs := rxv.just[int](1, 2, 3, 4, 5)
mut throttled := rxv.throttle_first_[int](mut obs, 100)
// emits: 1, then ignores until 100ms passes, then allows next first item through
```

---

## Transformation Operators

> Methods with an extra type param are **free functions** due to V 0.5.x constraints.
> See [docs/API.md](API.md#known-compiler-limitations) for details.

### `map_[T, U]`

```v ignore
mut nums := rxv.just[int](1, 2, 3)
mut strs := rxv.map_[int, string](mut nums, fn (v int) ?string {
	return v.str()
})
// emits: '1', '2', '3'
```

### `flat_map_[T, U]`

Maps each item to an observable, then merges their emissions.

```v ignore
mut obs := rxv.just[int](1, 2, 3)
mut result := rxv.flat_map_[int, int](mut obs, fn (v int) &rxv.ObservableImpl[int] {
	return rxv.just[int](v, v * 10)
})
// emits: 1, 10, 2, 20, 3, 30 (in order, since inner obs are tiny)
```

### `concat_map_[T, U]`

Same as `flat_map_` but inner observables are subscribed sequentially.

```v ignore
mut obs := rxv.just[int](1, 2)
mut result := rxv.concat_map_[int, string](mut obs, fn (v int) &rxv.ObservableImpl[string] {
	return rxv.just[string]('item-${v}', 'extra-${v}')
})
// emits: 'item-1', 'extra-1', 'item-2', 'extra-2'
```

### `.materialize()` and `.dematerialize()`

`materialize` turns each value and terminal signal into a `Notification[T]`.
A normally completed source emits a completion notification; an errored source
emits one error notification and then the materialized stream completes.
`dematerialize` restores those values and terminal signals.

```v ignore
mut source := rxv.just[int](1, 2, 3)
mut signals := source.materialize()
mut restored := signals.dematerialize()
// restored emits: 1, 2, 3
```

---

## Aggregation Operators

### `scan_[T, U]`

Emits each intermediate accumulated value.

```v ignore
mut obs := rxv.just[int](1, 2, 3, 4)
mut running_sum := rxv.scan_[int, int](mut obs, 0, fn (acc int, val int) int {
	return acc + val
})
// emits: 1, 3, 6, 10
```

### `reduce_[T, U]`

Emits only the final accumulated value.

```v ignore
mut obs := rxv.just[int](1, 2, 3, 4)
mut total := rxv.reduce_[int, int](mut obs, 0, fn (acc int, val int) int {
	return acc + val
})
// emits: 10
```

### `count_[T]`

```v ignore
mut obs := rxv.just[string]('a', 'b', 'c')
mut n := rxv.count_[string](mut obs)
// emits: 3
```

### `min_[T]` and `max_[T]`

Emit the smallest or largest item according to a comparator function `less`.

```v ignore
mut obs := rxv.just[int](3, 1, 4, 2)
mut lo := rxv.min_[int](mut obs, fn (a int, b int) bool { return a < b })
// emits: 1
```

```v ignore
mut obs := rxv.just[int](3, 1, 4, 2)
mut hi := rxv.max_[int](mut obs, fn (a int, b int) bool { return a < b })
// emits: 4
```

---

## Combination Operators

### `pairwise`

Emits each adjacent pair as a `Pair[T, T]`. The previous value is `first` and the
current one is `second`. A source with fewer than two values emits no pairs.

```v ignore
mut source := rxv.just[int](1, 2, 3)
mut pairs := source.pairwise()
// emits: (1, 2), (2, 3)
```

### `with_latest_from_[T, U]`

Only the source triggers an emission. Each `Pair[T, U]` holds the source value in
`first` and the latest update observed by the worker in `second`. After reading a
source value, the worker rechecks buffered updates before pairing. If it has not
observed any update by then, it skips that source value.

The two channels do not record a shared send order. An update queued during the
recheck can therefore pair with a source value that was sent earlier. When the
updates finish, the last value remains available until the source completes. An
error on either input ends the output with that error.

```v ignore
mut source := rxv.just[int](1, 2)
updates := chan rxv.Item[string]{cap: 1}
updates <- rxv.of[string]('ready')
updates.close()
mut other := rxv.from_channel[string](updates)
mut pairs := rxv.with_latest_from_[int, string](mut source, mut other)
// emits: (1, 'ready'), (2, 'ready')
```

### `merge[T]`

Interleaves emissions from two observables.

```v ignore
mut o1 := rxv.just[int](1, 2)
mut o2 := rxv.just[int](3, 4)
mut merged := rxv.merge[int](mut o1, mut o2)
// emits: 1, 2, 3, 4 (order may vary)
```

### `concat[T]`

Emits all items from each observable in order.

```v ignore
mut obs1 := rxv.just[int](1, 2)
mut obs2 := rxv.just[int](3, 4)
mut all := rxv.concat[int]([obs1, obs2])
// emits: 1, 2, 3, 4 (strictly in order)
```

### `merge_many[T]`

Interleaves emissions from any number of observables.

```v ignore
o1 := rxv.just[int](1, 2)
o2 := rxv.just[int](3, 4)
o3 := rxv.just[int](5, 6)
mut merged := rxv.merge_many[int]([o1, o2, o3])
// emits: 1..6 (order may vary)
```

### `merge_all[T]` and `merge_map_[T, U]`

`merge_all` flattens an observable of observables concurrently. `merge_map_` maps
each source value to an inner observable and merges them concurrently.

```v ignore
mut source := rxv.just[int](1, 2)
mut mapped := rxv.merge_map_[int, int](mut source, fn (v int) &rxv.ObservableImpl[int] {
	return rxv.just[int](v, v * 10)
})
// emits: 1, 10, 2, 20 (order may vary)
```

### `zip_[T, U]`

Pairs items from two observables at the same index as `Pair[T, U]`. Completes
when either observable completes.

```v ignore
mut left := rxv.just[int](1, 2, 3)
mut right := rxv.just[string]('a', 'b')
mut zipped := rxv.zip_[int, string](mut left, mut right)
// emits: (1, 'a'), (2, 'b')
```

### `combine_latest_[T, U]`

Emits the latest `Pair[T, U]` whenever either observable emits once both have
produced at least one value. When one completes, its last value is retained.

```v ignore
mut left := rxv.just[int](1, 2)
mut right := rxv.just[string]('a', 'b')
mut combined := rxv.combine_latest_[int, string](mut left, mut right)
```

### `fork_join_[T]`

Waits for all observables to complete and emits a slice of their final values in
input order. Completes empty if any observable emits no values.

```v ignore
o1 := rxv.just[int](1, 2)
o2 := rxv.just[int](10, 20)
mut joined := rxv.fork_join_[int]([o1, o2])
// emits: [2, 20]
```

### `amb[T]`

Subscribes to all observables and emits solely from the first one to emit a
value or error.

```v ignore
o1 := rxv.just[int](1, 2)
o2 := rxv.just[int](10, 20)
mut winner := rxv.amb[int](o1, o2)
```

---

## Error-Handling Operators

### `retry_[T]`

Resubscribes to the observable produced by `factory` on error, up to
`max_retries` times.

```v ignore
mut result := rxv.retry_[int](fn () &rxv.ObservableImpl[int] {
	return rxv.just[int](42)
}, 2)
```

### `retry_when_[T, U]`

Calls `notifier(err)` on each source error. Resubscribes when the notifier
emits a value, completes cleanly if it completes empty, or propagates its error.

```v ignore
mut result := rxv.retry_when_[int, int](fn () &rxv.ObservableImpl[int] {
	return rxv.just[int](42)
}, fn (_err IError) &rxv.ObservableImpl[int] {
	return rxv.timer(100)
})
```

### `catch_error_[T]`

Replaces a source error with the observable returned by `handler`.

```v ignore
mut source := rxv.throw[int](error('boom'))
mut recovered := rxv.catch_error_[int](mut source, fn (_err IError) &rxv.ObservableImpl[int] {
	return rxv.just[int](0)
})
// emits: 0
```

### `on_error_resume_next[T]`

Continues emitting from `fallback` if the source emits an error.

```v ignore
mut source := rxv.throw[int](error('boom'))
mut fallback := rxv.just[int](7, 8)
mut recovered := rxv.on_error_resume_next[int](mut source, mut fallback)
// emits: 7, 8
```

### `finally_[T]`

Invokes `callback` once when the source completes or errors.

```v ignore
mut source := rxv.just[int](1, 2)
mut wrapped := rxv.finally_[int](mut source, fn () {
	println('stream finished')
})
```

---

## Subjects

### `PublishSubject[T]`, `BehaviorSubject[T]`, `ReplaySubject[T]`, `AsyncSubject[T]`

Subjects act as both emitters (`on_next`, `on_error`, `on_complete`) and
observable sources (`observe`, `as_observable`).

```v ignore
mut subj := rxv.new_replay_subject[int](2)
subj.on_next(1)
subj.on_next(2)
subj.on_next(3)
subj.on_complete()
ch := subj.observe()
// replays: 2, 3
```

```v ignore
mut state := rxv.new_behavior_subject[string]('idle')
state.on_next('running')
// new subscribers immediately receive 'running'
```

---

## Higher-Order, Windowing & Buffering Operators

### `switch_latest[T]`

Subscribes to the most recently emitted inner observable and discards items from
previous inner observables.

```v ignore
mut switched := rxv.switch_latest[int](mut outer)
```

### `group_by_[T, K]`

Partitions source items into `GroupedObservable[T, K]` streams keyed by
`key_fn`.

```v ignore
mut source := rxv.just[int](1, 2, 3, 4)
mut grouped := rxv.group_by_[int, string](mut source, fn (v int) string {
	return if v % 2 == 0 { 'even' } else { 'odd' }
})
```

### `.window(count)`

Splits the source stream into consecutive inner observables containing up to
`count` items each.

```v ignore
mut windows := rxv.just[int](1, 2, 3, 4, 5).window(2)
// inner windows emit: [1, 2], [3, 4], [5]
```

### `.buffer(count)` and `.buffer_with_time(period_ms)`

`buffer` collects items into slices of size `count`. `buffer_with_time` flushes
items collected in each `period_ms` window. Both flush non-empty remainders on
completion.

```v ignore
mut batches := rxv.just[int](1, 2, 3, 4, 5).buffer(2)
// emits: [1, 2], [3, 4], [5]
```

---

## Backpressure Operators

### `.on_backpressure_block(buffer_size)`

Uses blocking sends bounded by `buffer_size` to pace upstream producers. Pass a
context with `rxv.with_context(ctx)` to support cancellation.

```v ignore
mut paced := rxv.just[int](1, 2, 3).on_backpressure_block(1)
```

### `.on_backpressure_drop(buffer_size)`

Drops incoming values when the downstream buffer is full; errors are always
forwarded.

```v ignore
mut dropped := rxv.just[int](1, 2, 3).on_backpressure_drop(2)
```

### `.on_backpressure_buffer(max_size)`

Queues items internally up to `max_size` (`0` for unbounded) while draining
downstream. Emits a buffer overflow error when `max_size > 0` and full.

```v ignore
mut buffered := rxv.just[int](1, 2, 3).on_backpressure_buffer(0)
```

---

## Utility Operators

### `.delay`

Shifts each emitted value forward in time by `delay_ms` milliseconds. Errors are
forwarded immediately.

```v ignore
mut obs := rxv.just[int](1, 2, 3).delay(50)
```

### `.start_with`

Prepends values before the source observable's emissions.

```v ignore
mut obs := rxv.just[int](3, 4).start_with(1, 2)
// emits: 1, 2, 3, 4
```

### `.tap`

Runs a side-effect callback for each value while forwarding items unchanged.

```v ignore
mut obs := rxv.just[int](1, 2, 3).tap(fn (v int) {
	println('saw ${v}')
})
```

### `.ignore_elements`

Discards all values and forwards only completion or errors.

```v ignore
mut obs := rxv.just[int](1, 2, 3).ignore_elements()
// emits nothing, then completes
```

### `.default_if_empty`

Emits a default value if the source completes without emitting any value.

```v ignore
mut obs := rxv.empty[int]().default_if_empty(42)
// emits: 42
```

### `.time_interval` and `.timestamp`

`time_interval` annotates each value with elapsed time since the previous value.
`timestamp` annotates each value with the wall-clock observation time.

```v ignore
mut timed := rxv.just[int](1, 2).time_interval()
mut stamped := rxv.just[int](1, 2).timestamp()
```

### `.timeout`

Emits an error if no item arrives within `timeout_ms` milliseconds.

```v ignore
mut obs := rxv.just[int](1, 2, 3).timeout(5000)
```

### `.for_each`

Subscribe with callbacks. Returns a done channel that closes on completion.

```v ignore
done := obs.for_each(
	fn (v int) { println(v) },
	fn (e IError) { eprintln('error: ${e}') },
	fn () { println('done') },
)
_ = <-done
```

---

## Mathematical Operators (f64 only)

### `.average_f64`

```v ignore
mut obs := rxv.just[f64](1.0, 2.0, 3.0)
mut avg := obs.average_f64()
// emits: 2.0
```

### `.sum_f64`

```v ignore
mut obs := rxv.just[f64](1.0, 2.0, 3.0)
mut total := obs.sum_f64()
// emits: 6.0
```
