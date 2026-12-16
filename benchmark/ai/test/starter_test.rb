# frozen_string_literal: true

require "minitest/autorun"
require "renewal_decision"

# The same passing example starts both submissions.
class StarterTest < Minitest::Test
  def test_small_valid_application_is_approved
    assert_equal :approve, RenewalDecision.evaluate(
      amount: 500, annual_budget_remaining: 2_000, manager_approved: false,
      vendor_active: true, risk_score: 12
    )
  end
end
