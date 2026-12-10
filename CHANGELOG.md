# Changelog

All notable changes to `ulises-jeremias/rxv` are documented in this file.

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
