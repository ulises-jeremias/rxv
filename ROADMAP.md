# RxV Roadmap

Reactive Extensions for the V programming language (`ulises-jeremias/rxv`).

## Released — `v0.1.0`

- Generic channel-backed `ObservableImpl[T]` with zero external dependencies.
- Creation factories (`just`, `from_slice`, `from_channel`, `create`, `empty`,
  `throw`, `range`, `repeat`, `interval`, `timer`, `defer_`).
- Filtering, transformation, aggregation, combination, timing, utility, and
  error-handling operators (`catch_error`, `on_error_resume_next`, `finally`,
  `materialize`/`dematerialize`).
- Full V `0.5.3` (`60dc762`) compatibility, hardened multi-OS CI (Linux & macOS),
  and automated API docs at `https://ulises-jeremias.github.io/rxv/`.

## Planned Backlog (Open Issues)

### Hot Observables & Multicasting
- `#22` — Subject types (`BehaviorSubject`, `ReplaySubject`, `AsyncSubject`)

### Combination Operators
- `#30` — `zip` operator
- `#31` — `combine_latest` operator
- `#42` — `fork_join` operator
- `#43` — `with_latest_from` and `pairwise` operators
- `#47` — Variadic `merge` and `merge_map`

### Flow Control, Timing & Resilience
- `#10` — `retry` and `retry_when` operators
- `#12` — `window` operator
- `#16` — `amb` operator
- `#17` — `switch` (`switch_latest`) operator
- `#19` — `group_by` operator
- `#20` / `#29` — `buffer` and `buffer_with_time`
- `#23` — Backpressure and consumer-paced flows
- `#35` — `delay` operator

### Documentation & Testing
- `#37` — Operator usage examples in `docs/OPERATORS.md`
- `#46` — Expanded test coverage for edge cases
- `#50` — Tutorial for combining observables (`merge`, `concat`, `zip`)
