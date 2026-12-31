# Tutorial 06 — Combining Observables

Real reactive programs rarely read from a single stream. RxV provides
operators to interleave, sequence, pair, and race multiple observables.

---

## Interleaving with `merge` and `merge_many`

`merge` subscribes to two observables at once and forwards each item as it
arrives. Use `merge_many` when you have a slice of observables.

```v
import ulises_jeremias.rxv

fn main() {
	mut a := rxv.just[int](1, 2, 3)
	mut b := rxv.just[int](10, 20, 30)
	mut merged := rxv.merge[int](mut a, mut b)
	done := merged.for_each(fn (v int) {
		print('${v} ')
	}, fn (e IError) {}, fn () {
		println('')
	})
	_ = <-done
}
```

---

## Sequencing with `concat`

`concat` waits for each observable to complete before subscribing to the next,
preserving strict group order.

```v
import ulises_jeremias.rxv

fn main() {
	first := rxv.just[int](1, 2)
	second := rxv.just[int](3, 4)
	mut seq := rxv.concat[int]([first, second])
	done := seq.for_each(fn (v int) {
		print('${v} ')
	}, fn (e IError) {}, fn () {
		println('')
	})
	_ = <-done
}
```

---

## Pairing by index with `zip_`

`zip_` waits until both sources emit an item at the same index and emits a
`Pair[T, U]`. It stops when either source completes.

```v
import ulises_jeremias.rxv

fn main() {
	mut ids := rxv.just[int](1, 2, 3)
	mut names := rxv.just[string]('a', 'b')
	mut paired := rxv.zip_[int, string](mut ids, mut names)
	done := paired.for_each(fn (p rxv.Pair[int, string]) {
		println('${p.first}: ${p.second}')
	}, fn (e IError) {}, fn () {})
	_ = <-done
}
```

---

## Latest values with `combine_latest_` and `with_latest_from_`

- `combine_latest_` emits a `Pair[T, U]` whenever either source emits, once
  both sources have emitted at least one value.
- `with_latest_from_` emits only when the primary source emits, pairing it with
  the latest value seen from the secondary source.

```v
import ulises_jeremias.rxv

fn main() {
	mut left := rxv.just[int](1, 2)
	mut right := rxv.just[string]('ready')
	mut combined := rxv.combine_latest_[int, string](mut left, mut right)
	done := combined.for_each(fn (p rxv.Pair[int, string]) {
		println('${p.first}-${p.second}')
	}, fn (e IError) {}, fn () {})
	_ = <-done
}
```

---

## Final values with `fork_join_`

`fork_join_` runs multiple observables concurrently and emits a single slice
containing the last value of each once all complete.

```v
import ulises_jeremias.rxv

fn main() {
	o1 := rxv.just[int](1, 2)
	o2 := rxv.just[int](10, 20)
	mut joined := rxv.fork_join_[int]([o1, o2])
	done := joined.for_each(fn (vals []int) {
		println(vals)
	}, fn (e IError) {}, fn () {})
	_ = <-done
}
```

---

## Consecutive pairs with `.pairwise()`

`pairwise` emits overlapping `(previous, current)` pairs starting with the
second value:

```v
import ulises_jeremias.rxv

fn main() {
	mut obs := rxv.just[int](10, 20, 35)
	mut diffs := obs.pairwise()
	done := diffs.for_each(fn (p rxv.Pair[int, int]) {
		println('${p.first} -> ${p.second}')
	}, fn (e IError) {}, fn () {})
	_ = <-done
}
```

---

## Operator comparison

| Operator | Trigger | Completion |
|----------|---------|------------|
| `merge` / `merge_many` | Any source emits | All sources complete |
| `concat` | Current source emits | Last source completes |
| `zip_` | Both sources emit next index | Either source completes |
| `combine_latest_` | Either source emits (after both emit) | Both sources complete |
| `with_latest_from_` | Primary source emits | Primary source completes |
| `fork_join_` | All sources complete | After emitting last values |
| `pairwise` | Each item from the 2nd onward | Source completes |
| `amb` | First source to emit wins | Winner completes |
