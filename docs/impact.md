# Which tests reached this code?

Run `impact` from the project root with a full JSON snapshot. The command reads the report and checks the requested source file. It never loads application code or runs tests.

```sh
bundle exec branchproof impact app/models/order.rb --snapshot before.json
bundle exec branchproof impact app/models/order.rb:42 --snapshot before.json --json
```

A path selects every decision recorded for that file. A line selects all recorded expressions spanning that line, including multiline expressions. Use a project-relative path and the line number **from the snapshot**.

## Reading the result

- **Reaching tests** own at least one completed observation of a selected decision. A test can reach a decision while skipping an operand.
- **Canonical witnesses** are the subset that own either vector in a recorded MC/DC proof pair for a selected decision. One witness alone may supply only half the proof. Other tests may also provide equivalent evidence.
- **Unattributed executions** have no recorded test owner. An empty test list does not establish that the code never ran.

Use these results to choose where to start testing. They cannot establish which tests will be affected by a change or whether an assertion would catch a regression.

## Freshness and reruns

`current` means the requested file matches the snapshot's SHA-256 digest. `stale` means its contents changed. `unavailable` means the comparison could not be made, for example when the file is absent or resolves outside the project. Only this source file is checked. Test files, dependencies and the rest of the checkout can still differ.

For a current source and a complete run, the command can suggest an RSpec example by ID or a whole Minitest file. Unrecognized or unsafe selectors receive no suggestion. Review commands before running them in a trusted checkout. Refresh the snapshot after edits.

## JSON and exit status

`--json` emits `branchproof.impact.v1` with `target`, `source_status`, `complete`, `decision_ids`, `reaching_tests`, `witness_tests` and `unattributed_count`. Both test arrays contain unique entries ordered by ID with `id`, `name` and a nullable `rerun` command.

Exit 0 means the historical query succeeded against a complete, finalized, passing run. Source freshness is reported separately. Exit 2 indicates invalid input, no matching decision, or an incomplete or failed run. For an incomplete run, inspect any available evidence with care.
