# Exercism Roc Exercises Corpus

Self-contained practice exercises vendored from [exercism/roc](https://github.com/exercism/roc)
under the MIT License (see [LICENSE](LICENSE)).

- **Upstream commit**: `00cb785f550b5d7d42991d75f9ffc6dbae4ff303` (`Upgrade to Roc 0.1.0_RC1 (#261)`)
- **Included (129 exercises)**: Every standalone practice exercise with zero external URL package or platform dependencies, using each exercise's reference example solution paired with its official `*-test.roc` test suite (and text fixtures for `grep`).
- **Excluded (15 exercises requiring external network packages/platforms)**:
  `anagram`, `baffling-birthdays`, `dnd-character`, `gigasecond`, `ledger`, `markdown`, `meetup`, `micro-blog`, `paasio`, `parallel-letter-frequency`, `reverse-string`, `robot-name`, `sgf-parsing`, `simple-cipher`, `swift-scheduling`

## Running

```sh
python3 tools/bench_native/bench_native.py --suite exercism
```
