# Do coverage hints help an agent write better tests?

Two independent writers get the same renewal policy, Ruby implementation
and starter test. Only one sees Branchproof output. After they finish,
the same six single-edit mutations challenge both suites.

## Replay the pilot

From the repository root with Ruby 4 and the development bundle installed,
run each command separately.

```sh
bundle exec ruby benchmark/ai/run.rb
MEANINGFUL_ASSERTIONS=33 bundle exec ruby benchmark/ai/run.rb benchmark/ai/samples/blind
MEANINGFUL_ASSERTIONS=20 bundle exec ruby benchmark/ai/run.rb benchmark/ai/samples/assisted
```

| Submission | Tests | Behavioral assertions | Conditions proven | Mutants detected |
| --- | ---: | ---: | ---: | ---: |
| Starter | 1 | 1 | — | 0/6 |
| AI alone | 12 | 33 | 14/14 | 6/6 |
| AI with Branchproof | 9 | 20 | 14/14 | 6/6 |

Both submissions detected every seeded defect. This single fixture does
not establish which approach is better. The unassisted writer corrected
one over-budget fixture after a failing test. The assisted writer saw
the starter report. Its follow-up command hit a local dependency error,
so the evaluator ran both final suites with the same Ruby setup. The
samples include formatting edits. No authoring time or token counts
were available. Runner seconds measure test execution only.

## Run another pair

Use fresh directories containing only `SPEC.md`, `lib/` and `test/`.
Keep the runner, samples and results hidden. Use the same model, time
budget and permissions for both writers. Give both the following request.

> Write focused Minitest tests for every behavior you consider important.
> Keep the starter and implementation unchanged. Put new tests in
> test/extra_test.rb and require "renewal_decision". Run the tests and
> correct any failures.

Ask only the assisted writer to inspect the Branchproof summary before
writing tests and after each change. In each copy run the following
command with Branchproof installed to measure the final coverage.

```sh
branchproof analyze 'lib/**/*.rb' --test 'test/**/*_test.rb' --view summary
```

Freeze the submissions. Review the tests before executing them. Run
`bundle exec ruby benchmark/ai/run.rb PATH_TO_TEST_DIRECTORY` for each.
The runner always supplies the original starter. It executes each variant
in a fresh Ruby process and rejects failing baselines, errors, empty runs,
skips and changes in test count. A survivor identifies a behavior that
the submitted assertions did not distinguish. Other gaps may remain.

Record `INPUT_TOKENS`, `OUTPUT_TOKENS`, `AUTHOR_SECONDS` and
`MEANINGFUL_ASSERTIONS` as environment variables when available. Missing
values remain unknown. For the last metric, count executed assertions
checking the returned decision or preservation of the input, including
the starter. Report repeated runs and variation before drawing conclusions.
