Output tmp/demos/refund-walkthrough.mp4
Source docs/demos/refund/setup.tape

Type "# Refunds  /  Block disputed payments"
Enter
Type "cat lib/payment.rb"
Enter
Wait+Line /\$$/
Sleep 10s
Ctrl+L

Type "# What changed since the last commit?"
Enter
Type "bundle exec branchproof review"
Enter
Wait+Line /\$$/
Sleep 10s
Ctrl+L

Type "# The existing tests cover every line and both refund outcomes."
Enter
Type "bundle exec ruby measure.rb"
Enter
Wait+Line /\$$/
Sleep 9s
Ctrl+L

Type "# Would those tests catch the old behavior?"
Enter
Type "bundle exec branchproof regression --base HEAD --test test/payment_test.rb"
Enter
Wait+Line /\$$/
Sleep 8s
Ctrl+L

Type "# Which condition can still change without a test failing?"
Enter
Type "bundle exec branchproof check --save before.json"
Enter
Wait+Line /\$$/
Screenshot tmp/demos/refund-gap.png
Sleep 12s
Ctrl+L

Type "# Which tests exercised this rule?"
Enter
Type "bundle exec branchproof impact lib/payment.rb:5 --snapshot before.json"
Enter
Wait+Line /\$$/
Screenshot tmp/demos/refund-impact.png
Sleep 10s
Ctrl+L

Type "# A paid but disputed payment must be denied."
Enter
Type "cp dispute.rb test/dispute_test.rb"
Enter
Wait+Line /\$$/
Type "cat test/dispute_test.rb"
Enter
Wait+Line /\$$/
Sleep 10s
Ctrl+L

Type "# Replay the same assertion against both versions."
Enter
Type "bundle exec branchproof regression --base HEAD --test test/dispute_test.rb"
Enter
Wait+Line /\$$/
Screenshot tmp/demos/refund-proof.png
Sleep 10s
Ctrl+L

Type "# Did the test close the gap?"
Enter
Type "bundle exec branchproof check --save after.json"
Enter
Wait+Line /\$$/
Type "bundle exec branchproof verify before.json after.json"
Enter
Wait+Line /\$$/
Screenshot tmp/demos/refund-verified.png
Sleep 10s
