Output docs/demos/refund.gif
Source docs/demos/refund/setup.tape

Type "# A disputed payment must never be refunded."
Enter
Type "bundle exec branchproof review"
Enter
Wait+Line /\$$/
Sleep 6s
Ctrl+L

Type "# Three tests pass. Which case is missing?"
Enter
Type "bundle exec branchproof check --save before.json"
Enter
Wait+Line /\$$/
Sleep 8s
Ctrl+L

Type "# Add the disputed payment test."
Enter
Type "cp dispute.rb test/dispute_test.rb"
Enter
Wait+Line /\$$/
Type "cat test/dispute_test.rb"
Enter
Wait+Line /\$$/
Sleep 6s
Ctrl+L

Type "# Does the new test fail on the old code?"
Enter
Type "bundle exec branchproof regression --base HEAD --test test/dispute_test.rb"
Enter
Wait+Line /\$$/
Sleep 6s
Ctrl+L

Type "bundle exec branchproof check --save after.json"
Enter
Wait+Line /\$$/
Type "bundle exec branchproof verify before.json after.json"
Enter
Wait+Line /\$$/
Sleep 6s
