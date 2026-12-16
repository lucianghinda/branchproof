# Review changed Ruby decisions

Run `review` from the project root to compare tracked Ruby files with a Git commit. It parses both versions with Prism. It does not load the application, run tests or measure coverage.

```sh
bundle exec branchproof review
bundle exec branchproof review --base origin/main app/models lib/policy.rb
bundle exec branchproof review --base HEAD~1 --json
```

The default base is `HEAD`. The comparison includes staged and unstaged edits and any commits since the selected base. Git compares directly with that commit. Paths select files or directories under the current directory. Only tracked `.rb` files participate. Stage new files to include them.

## Reading a finding

Suppose `Policy#allow?` changes from `paid?` to `paid? && active?`. An `operand_added` finding identifies `active?`. Check what happens when payment is missing, when payment succeeds but the account is inactive, and when both checks pass. Confirm that the second call can be skipped safely.

| Finding | What to check |
| --- | --- |
| `operand_added`, `operand_removed` | Which short-circuit operands run, which side effects may change and which value is returned |
| `operator_changed` | Inputs that distinguish the old and new operators, such as one truthy and one falsey operand |
| `boundary_changed` | Equality and values immediately on either side of the old and new thresholds |
| `predicate_changed` | Changed inputs, order, grouping or control flow such as switching from `if` to `unless` |
| `decision_added`, `decision_removed` | New alternatives or behavior that used to be guarded |
| `ambiguous` | Inspect the method manually because the remaining expressions cannot be paired uniquely |

The review covers `if`, `unless`, `while` and `until` predicates, logical expressions and common comparisons. It recognizes changes between strict and inclusive comparisons and numeric thresholds on the right. It compares syntax, so the risk is a test suggestion. Ruby can overload comparisons, and a logical expression can select a value.

Within a file, review groups candidates by lexical owner and expression context. It matches unchanged syntax first, ignoring comments, spacing and line shifts. It reports a unique remaining pair or flags ambiguity. A method rename can appear as a removal and an addition. Reordered unchanged decisions, dynamic method definitions and changes confined to branch bodies can escape detection. An empty result gives no guarantee of equivalent behavior.

## JSON and exit status

`--json` emits `branchproof.review.v1` with `base`, `base_commit`, `files`, `complete`, `status` and `findings`. Each finding includes the path, lexical method or scope, kind, risk and available line numbers. `old_line` refers to the base and `line` to the current file. Matched expressions include before and after source, so review output may contain sensitive literals.

Exit 0 means the comparison finished, including when it found changes. Exit 2 means invalid input or an incomplete review. Ambiguous matches produce a report with `complete: false`. An invalid base, unreadable file or parse error can stop the command before it emits a report.
