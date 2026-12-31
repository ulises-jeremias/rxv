# Changelog

All notable changes to `ulises-jeremias/rxv` are documented in this file.

## [0.2.0] - 2026-12-31

### Added
- Combination operators (`combination.v`): `pairwise`, `with_latest_from_` (#61),
  `zip_`, `combine_latest_`, `fork_join_`, `amb`, `merge_many`, `merge_all`,
  and concurrent `merge_map_` (#62).
- Error-handling operators (`error_handling.v`): `retry_` and `retry_when_`
  using factory-based resubscription (#62).
- Timing operator (`observable.v`): `.delay(delay_ms)` with a monotonic-clock
  FIFO queue that forwards errors immediately (#62).
- Subjects (`subjects.v`): `PublishSubject[T]`, `BehaviorSubject[T]`,
  `ReplaySubject[T]` (bounded and unbounded), and `AsyncSubject[T]` (#63).
- Higher-order, windowing, and buffering operators (`higher_order.v`):
  `switch_latest`, `group_by_`, `.window(count)`, `.buffer(count)`, and
  `.buffer_with_time(period_ms)` (#63).
- Backpressure operators (`backpressure.v`): `.on_backpressure_block`,
  `.on_backpressure_drop`, and `.on_backpressure_buffer` with context
  cancellation support (#63).
- Documentation and test coverage (#64): completed `defer_` and `repeat`
  tests, added usage examples for remaining operators in `docs/OPERATORS.md`,
  and added Tutorial 06 (`docs/tutorials/06-combining.md`).

### Fixed
- Simplified `defer_` to spawn `obs_defer_run` directly, avoiding the nested
  generic closure hang on V 0.5.2/0.5.3 (#64).
- Switched `for_each`'s internal bridge channel to `option.build_channel_t[T]()`
  so slice-emitting observables (`fork_join_`, `buffer`) work with
  `.for_each()` on V 0.5.3 (#64).

## [0.1.0] - 2026-12-10

### Added
- Generic channel-backed ReactiveX implementation (`ObservableImpl[T]`) for V
  with zero external dependencies.
- Creation, filtering, transformation, aggregation, combination, timing,
  error-handling (`catch_error`, `on_error_resume_next`, `finally`), and
  `materialize` / `dematerialize` (#59) operators.
- Project governance and documentation files (`AGENTS.md`, `ROADMAP.md`,
  `SECURITY.md`, `CODE_OF_CONDUCT.md`, `CHANGELOG.md`).
- Hardened CI/CD workflows pinned to V `0.5.3` (`60dc762`) with Linux and macOS
  coverage.

### Fixed
- Fixed immutability error in `time_interval` (`observable.v`) caught by V
  `0.5.3`'s stricter generic checker.
- Removed phantom `subdirs: ['src']` entry from `v.mod`.
