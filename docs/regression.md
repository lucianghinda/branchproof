# Does this test catch the change?

Run from the project root with a trusted Git revision and one current test
file. Use a disposable test database and credentials suitable for tests.
Both revisions execute with your account's permissions. Temporary directories
isolate ordinary relative file writes. Network, databases, absolute paths and
other external state remain shared.

```sh
bundle exec branchproof regression --base origin/main --test test/models/policy_test.rb
bundle exec branchproof regression --base HEAD --test spec/models/policy_spec.rb --json
```

For a change from `age > 18` to `age >= 18`, assert that a person aged 18
qualifies. An assertion about age 19 should pass on both revisions.

| Result | Exit | Interpretation |
| --- | --- | --- |
| `demonstrated` | 0 | All current tests passed. The same test IDs ran against the base. At least one assertion failed there. Every failing test executed code in a common changed file in both runs. |
| `not_demonstrated` | 1 | Both runs passed with matching test IDs. |
| `inconclusive` | 2 | Evidence was insufficient. Check the reason, then run the test normally for diagnostics. Invalid input also exits 2 and can produce only a stderr message. |

The JSON schema is `branchproof.regression.v1`. Look at `base_commit`,
`files`, `failures` and the per-test records in `current` and `base`.
Each `reached` entry gives the first line or method call observed in a changed
file during that test, including hooks. A hit does not establish which
decision caused the failure. Inspect the assertion and repeat flaky runs.
The command discards child stdout and stderr.

## Replay scope

- Branchproof copies tracked working files and the selected test, which may
  be untracked. Stage other new files first. Symlinks and submodules are
  unsupported. Ignored dependencies, Git metadata and untracked helpers are
  absent. Install dependencies before replay.
- It runs the current copy first. If it passes, a fresh copy at the same path
  uses the base commit's versions of changed tracked Ruby files under `app/`
  and `lib/`. Tests, configuration and dependency declarations stay current.
  Use a different verification method for changes outside these directories.
- Use one serial Minitest `test/**/*_test.rb` or RSpec `spec/**/*_spec.rb`
  file. Each process gets seed 1, test Rails and Rack environments, and a
  60-second timeout. Missing APIs, unexpected exceptions, skips, empty runs,
  changed test IDs and absent execution evidence cannot demonstrate a regression.
  Load-time changes can therefore be inconclusive.
- Replay recognizes plain Minitest assertions and RSpec expectation failures.
  Custom failures may be inconclusive. The command does not change MC/DC,
  select a minimal suite or replace a normal test run.

## Reproduce the workflow

From the Branchproof repository, run `bundle exec ruby benchmark/development.rb`.
The disposable fixture checks a changed boundary, a reaching test without a
witness pair, and all three replay outcomes. It prints wall time and JSON bytes
for each command, including process startup. This small example checks the
workflow and gives a local timing reference. Use your own project to estimate
the cost of copying files and booting the application.
