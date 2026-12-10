# AGENTS.md — Contributor & AI Agent Guide for `ulises-jeremias/rxv`

This repository implements Reactive Extensions (ReactiveX) for the V programming
language (`v.mod`: `ulises_jeremias.rxv`, zero external dependencies).

## Architecture & Layout

- All core V module sources live at the repository root (`observable.v`,
  `factory.v`, `combination.v`, `transformation.v`, `notification.v`,
  `item.v`, `iterable.v`, `iterable_channel.v`, `option.v`, `types.v`).
- Tests live alongside sources as `*_test.v`.
- Runnable examples live under `examples/` and tutorials under `docs/tutorials/`.
- Never add phantom `subdirs` entries to `v.mod`.

## Local Verification

Install or symlink the repository at `~/.vmodules/ulises_jeremias/rxv`, then run:

```sh
v fmt -verify .
v check-md .
v test .
```

All Markdown files must keep prose lines under 100 characters (`v check-md .`).
Always test on the pinned V `0.5.3` compiler baseline (`60dc762`).

## Contribution Rules

- Keep PRs focused and link the corresponding GitHub issue (`Fixes #n` / `Refs #n`).
- Add focused `*_test.v` coverage and update `docs/OPERATORS.md` for new operators.
- Never suppress compiler warnings or weaken assertions to make tests pass.
