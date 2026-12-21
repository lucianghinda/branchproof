# Terminal demos

## Can a disputed payment still be refunded?

The [refund GIF](refund.gif) follows a change from `paid && !refunded`
to `paid && !refunded && !disputed`. The original tests exercise all five
executable lines and both branches in `lib/payment.rb`. Those tests also
pass with the old rule. The new assertion checks that a disputed payment
is denied, even when it was paid and has never been refunded.

The [walkthrough](walkthrough.tape) measures Ruby coverage, compares the
rules, finds the tests reaching the decision and replays the new assertion.
The final comparison should show one gap closed and zero regressions.

The [agent tape](agent.tape) shows a [Ruby client](refund/agent.rb) reading
selected JSON fields. It uses a prepared test based on the refund policy.
The client makes no model calls. The developer supplies the expected result.

## Try it without recording

From the Branchproof checkout with the development bundle installed,
run these commands in a new shell. The setup script creates a local Git
commit in the empty demo directory.

```sh
export BUNDLE_GEMFILE="$PWD/Gemfile"
cd "$(ruby -rtmpdir -e 'puts Dir.mktmpdir("refund-")')"
ruby "$(dirname "$BUNDLE_GEMFILE")/docs/demos/refund/prepare.rb"
bundle exec ruby measure.rb
```

Continue with the [refund commands](../../README.md#find-the-test-that-catches-a-change)
in that shell. Close it afterwards to restore your usual bundle.

## Access checks

Two [VHS](https://github.com/charmbracelet/vhs) recordings use the README's
access check and live Branchproof output:

- [MC/DC](mcdc.gif): passing tests and complete decision coverage, an unproven
  suspension condition, then the additional test and passing MC/DC gate.
- [Decision table](decision-table.gif): the missing `TT` rule, then all three
  short-circuit rules covered.

`suspension_test.rb` loads the original two tests and adds a third. No output is
mocked or rewritten. The tapes clear the screen between scenes; longer reports
scroll naturally. The README provides a static, accessible explanation too.

## Record again

Install Git, VHS, ffmpeg, and ttyd, and select CRuby 4.0 or newer. From the repository
root, with the development bundle installed:

```sh
bundle install
ruby docs/demos/record.rb
```

Pass tape names to record a subset, for example
`ruby docs/demos/record.rb refund walkthrough agent`. With no arguments
the helper runs all five. Each payment recording creates a fresh temporary
Git repository with the old implementation committed and the new rule in
the working tree. The helper uses this checkout's bundle and removes each
temporary project afterwards.

GIFs go to `docs/demos/`. The longer videos are written to
`tmp/demos/refund-walkthrough.mp4` and `tmp/demos/refund-agent.mp4`.
Review screenshots and access examples also go in ignored `tmp/demos/`.
Recording replaces previous outputs.

To change the demo, edit the sample Ruby files or tapes, rerun the command, and
review the screenshots and GIFs. Verify that the initial MC/DC gate fails with
passing tests, the final gate passes, and the table changes from 2/3 to 3/3.
The GIFs are documentation assets and are not included in the gem package.
