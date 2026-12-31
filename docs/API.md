# RxV API Reference

> **Note:** RxV targets V 0.5.x. Due to compiler limitations, methods with
> additional type parameters are exposed as free functions with a `_` suffix
> (e.g. `map_`, `scan_`, `reduce_`).

---

## Table of Contents

- [Item\[T\]](#itemt)
- [ObservableImpl\[T\]](#observableimplt)
- [Factory Functions](#factory-functions)
- [Filtering Operators](#filtering-operators)
- [Timing Operators (free functions)](#timing-operators)
- [Transformation Operators](#transformation-operators)
- [Aggregation Operators (free functions)](#aggregation-operators)
- [Combination Operators](#combination-operators)
- [Utility Operators](#utility-operators)
- [Mathematical Operators (f64)](#mathematical-operators)
- [Options](#options)
- [Known Compiler Limitations](#known-compiler-limitations-v-05x)

---

## Item\[T\]

The fundamental unit emitted by an Observable.

```v ignore
pub struct Item[T] {
pub:
	value     T
	has_value bool
	err       IError
}
```

| Function | Description |
|----------|-------------|
| `of[T](value T) Item[T]` | Creates a value item |
| `from_error[T](err IError) Item[T]` | Creates an error item |
| `(i Item[T]) is_error() bool` | Returns true if item carries an error |
| `(i Item[T]) get_value() T` | Returns the value (only valid when `has_value == true`) |

---

## ObservableImpl\[T\]

The core type representing a stream of `Item[T]` values.

```v ignore
pub struct ObservableImpl[T] { ... }
```

| Method | Returns | Description |
|--------|---------|-------------|
| `observe(...opts) chan Item[T]` | channel | Subscribe and receive items |
| `filter(predicate, ...opts)` | `&ObservableImpl[T]` | Keep only matching items |
| `take(n u32, ...opts)` | `&ObservableImpl[T]` | Emit at most `n` items |
| `skip(n u32, ...opts)` | `&ObservableImpl[T]` | Skip the first `n` items |
| `take_last(n u32, ...opts)` | `&ObservableImpl[T]` | Emit only the last `n` items |
| `distinct(...opts)` | `&ObservableImpl[T]` | Suppress duplicates |
| `distinct_until_changed(...opts)` | `&ObservableImpl[T]` | Suppress consecutive duplicates |
| `first(...opts)` | `&ObservableImpl[T]` | Emit only the first item |
| `last(...opts)` | `&ObservableImpl[T]` | Emit only the last item |
| `timeout(ms int, ...opts)` | `&ObservableImpl[T]` | Error if no item within `ms` |
| `contains(pred, ...opts)` | `&ObservableImpl[bool]` | Emit true if any item satisfies predicate |
| `is_empty(...opts)` | `&ObservableImpl[bool]` | Emit true if source completes without items |
| `element_at(index u32, ...opts)` | `&ObservableImpl[T]` | Emit item at index |
| `all(pred, ...opts)` | `&ObservableImpl[bool]` | Emit true if all items satisfy predicate |
| `any(pred, ...opts)` | `&ObservableImpl[bool]` | Emit true if any item satisfies predicate |
| `find(pred, ...opts)` | `&ObservableImpl[T]` | Emit the first item satisfying predicate |
| `for_each(next, err, done, ...opts)` | `chan int` | Subscribe with callbacks |
| `average_f64(...opts)` | `&ObservableImpl[f64]` | Average (f64 observable only) |
| `sum_f64(...opts)` | `&ObservableImpl[f64]` | Sum (f64 observable only) |

---

## Factory Functions

Functions that create new Observables.

| Function | Description |
|----------|-------------|
| `just[T](items ...T)` | Emit fixed values |
| `from_slice[T](items []T)` | Emit items from a slice |
| `from_channel[T](ch chan Item[T])` | Wrap an existing channel |
| `create[T](producer ProducerFn[T])` | Create from a producer function |
| `empty[T]()` | Complete immediately, emit nothing |
| `throw[T](err IError)` | Emit one error, then complete |
| `range(start, count int)` | Emit `count` integers from `start` |
| `repeat[T](value T, count int)` | Emit `value` exactly `count` times |
| `interval(period_ms int)` | Emit 0, 1, 2, … every `period_ms` ms (never completes) |
| `timer(delay_ms int)` | Emit `0` after `delay_ms` ms, then complete |
| `defer_[T](factory fn() &ObservableImpl[T])` | Lazily evaluate factory per subscription |

---

## Filtering Operators

| Function / Method | Description |
|-------------------|-------------|
| `.filter(predicate PredicateFn[T])` | Emit only items passing the predicate |
| `.take(n u32)` | Emit at most `n` items |
| `.skip(n u32)` | Skip the first `n` items |
| `.take_last(n u32)` | Emit only the last `n` items |
| `.first()` | Emit only the first item |
| `.last()` | Emit only the last item |
| `.distinct()` | Suppress all previously seen items |
| `.distinct_until_changed()` | Suppress consecutive duplicate items |
| `.timeout(ms int)` | Error if no item received within `ms` milliseconds |
| `.contains(pred PredicateFn[T])` | Emit true if any item satisfies predicate |
| `.is_empty()` | Emit true if source completes without emitting any item |
| `.element_at(index u32)` | Emit the item at the given index |
| `.all(pred PredicateFn[T])` | Emit true if all items satisfy the predicate |
| `.any(pred PredicateFn[T])` | Emit true if at least one item satisfies the predicate |
| `.find(pred PredicateFn[T])` | Emit the first item that satisfies the predicate |

---

## Timing Operators

> Due to V 0.5.x compiler limitations, timing operators are **free functions**.
> Workers are spawned at operator call time (not at subscribe time).
> All workers honor context cancellation via `o.parent.done()`.

| Function | Description |
|----------|-------------|
| `debounce_[T](mut o, delay_ms int)` | Emit an item only after `delay_ms` of silence |
| `sample[T](mut o, period_ms int)` | Emit the most recent item every `period_ms` |
| `throttle_first_[T](mut o, delay_ms int)` | Emit first item, suppress until `delay_ms` expires |

---

## Transformation Operators

> Due to V 0.5.x compiler limitations, operators that transform to a different
> type `U` are exposed as **free functions** rather than methods.

| Function | Description |
|----------|-------------|
| `map_[T, U](mut o, apply MapFn[T,U])` | Transform each item to a different type |
| `flat_map_[T, U](mut o, mapper fn(T) &ObservableImpl[U])` | Map then flatten inner observables |
| `concat_map_[T, U](mut o, mapper fn(T) &ObservableImpl[U])` | Like flat_map_ but sequential |

---

## Aggregation Operators

> All free functions due to V 0.5.x type constraints.

| Function | Description |
|----------|-------------|
| `scan_[T, U](mut o, seed U, accumulator fn(U, T) U)` | Emit each intermediate accumulated value |
| `reduce_[T, U](mut o, seed U, accumulator fn(U, T) U)` | Emit only the final accumulated value |
| `count_[T](mut o)` | Emit the total number of items |

---

## Combination Operators

| Function | Description |
|----------|-------------|
| `merge[T](mut o1, mut o2)` | Interleave emissions from two observables |
| `merge_many[T](observables []&ObservableImpl[T])` | Interleave emissions from N observables |
| `merge_all[T](mut o)` | Flatten an observable of observables concurrently |
| `merge_map_[T, U](mut o, mapper)` | Map to inner observables and merge concurrently |
| `zip_[T, U](mut o1, mut o2)` | Pair items at the same index as `Pair[T, U]` |
| `combine_latest_[T, U](mut o1, mut o2)` | Emit latest pair when either emits |
| `fork_join_[T](observables []&ObservableImpl[T])` | Emit final value of each once all complete |
| `amb[T](observables ...&ObservableImpl[T])` | Emit solely from the first observable to emit |
| `.pairwise()` | Emit adjacent values as `Pair[T, T]` |
| `with_latest_from_[T, U](mut o, mut other)` | Pair with the latest observed update |
| `concat[T](observables []&ObservableImpl[T])` | Emit all items from each observable sequentially |

---

## Error-Handling Operators

| Function | Description |
|----------|-------------|
| `retry_[T](factory, max_retries int)` | Resubscribe on error up to `max_retries` times |
| `retry_when_[T, U](factory, notifier)` | Resubscribe when notifier emits for a source error |

---

## Subjects

| Type / Constructor | Description |
|--------------------|-------------|
| `new_publish_subject[T](opts...)` | Multicasts only items emitted after subscription |
| `new_behavior_subject[T](initial, opts...)` | Emits initial or latest value to new subscribers |
| `new_replay_subject[T](buffer_size, opts...)` | Replays last N (or all) items to new subscribers |
| `new_async_subject[T](opts...)` | Emits only the last value upon completion |

---

## Higher-Order, Buffering & Backpressure

| Method / Function | Description |
|-------------------|-------------|
| `switch_latest[T](mut o)` | Emit only from the latest inner observable |
| `group_by_[T, K](mut o, key_fn)` | Partition source items into keyed inner observables |
| `.window(count int)` | Split stream into inner observables of up to `count` |
| `.buffer(count int)` | Collect items into slices of size `count` |
| `.buffer_with_time(period_ms int)` | Collect items emitted in each `period_ms` window |
| `.on_backpressure_block(buffer_size int)` | Block upstream sends when downstream buffer is full |
| `.on_backpressure_drop(buffer_size int)` | Drop incoming values when downstream buffer is full |
| `.on_backpressure_buffer(max_size int)` | Queue up to `max_size` items (0 = unbounded) |

---

## Utility Operators

| Method / Function | Description |
|-------------------|-------------|
| `.delay(ms int)` | Shift each emitted value forward by `ms` milliseconds |
| `.timeout(ms int)` | Emit error if no item received within `ms` milliseconds |
| `timer(delay_ms int)` | Emit `0` once after delay, then complete |
| `interval(period_ms int)` | Emit sequential integers forever at given period |

---

## Mathematical Operators

Only available on `ObservableImpl[f64]`.

| Method | Description |
|--------|-------------|
| `.average_f64()` | Compute the arithmetic mean of all f64 items |
| `.sum_f64()` | Compute the sum of all f64 items |

---

## Options

Pass options to any operator using `with_*` constructors:

```v ignore
obs.filter(pred, rxv.with_buffer_size(32), rxv.with_context(ctx))
```

| Option constructor | Description |
|--------------------|-------------|
| `with_buffer_size(n int)` | Set channel buffer capacity |
| `with_pool(n int)` | Set worker pool size |
| `with_context(ctx context.Context)` | Attach a cancellation context |
| `with_eager_observation()` | Subscribe immediately (eager mode) |
| `with_error_strategy(strategy)` | `stop_on_error` or `continue_on_error` |

---

## Known Compiler Limitations (V 0.5.x)

| Limitation | Workaround |
|------------|-----------|
| Methods cannot have additional type parameters | Use free functions with `_` suffix (`map_`, `scan_`, etc.) |
| `?T` optional in generic struct → codegen bug | `has_value bool` + `get_value()` pattern |
| `select` with generic channels → wrong buffer types | `try_pop`/`try_push` polling loops |
| Generic `spawn` closures can't capture `mut` variables | Channel-capture pattern |
