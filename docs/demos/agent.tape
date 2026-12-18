Output tmp/demos/refund-agent.mp4
Source docs/demos/refund/setup.tape

Type "# Agent workflow  /  A Ruby client reads Branchproof JSON"
Enter
Type "# Goal: block refunds on disputed payments."
Enter
Sleep 4s
Ctrl+L
Type "bundle exec ruby agent.rb inspect"
Enter
Wait+Line /\$$/
Screenshot tmp/demos/agent-gap.png
Sleep 12s
Ctrl+L

Type "# The rule supplies the expectation. Review the proposed test."
Enter
Type "cat dispute.rb"
Enter
Wait+Line /\$$/
Sleep 8s
Ctrl+L

Type "# Apply the test, replay it and verify the saved evidence."
Enter
Type "bundle exec ruby agent.rb replay"
Enter
Wait+Line /\$$/
Screenshot tmp/demos/agent-proof.png
Sleep 12s
