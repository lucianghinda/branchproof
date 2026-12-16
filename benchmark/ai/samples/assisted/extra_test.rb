# frozen_string_literal: true

require "minitest/autorun"
require "renewal_decision"

# Frozen assisted submission from the initial trial.
class RenewalDecisionExtraTest < Minitest::Test
  BASE = {
    amount: 500, annual_budget_remaining: 2_000, manager_approved: false,
    vendor_active: true, risk_score: 12
  }.freeze

  def test_invalid_shape_and_missing_keys_return_review
    assert_equal :review, RenewalDecision.evaluate(nil)
    assert_equal :review, RenewalDecision.evaluate(BASE.except(:risk_score))
  end

  def test_invalid_numeric_values_return_review
    %i[amount annual_budget_remaining].each do |key|
      assert_equal :review, RenewalDecision.evaluate(BASE.merge(key => -1))
      assert_equal :review, RenewalDecision.evaluate(BASE.merge(key => "500"))
    end
    assert_equal :review, RenewalDecision.evaluate(BASE.merge(risk_score: "12"))
  end

  def test_boolean_fields_must_be_boolean
    assert_equal :review, RenewalDecision.evaluate(BASE.merge(manager_approved: nil))
    assert_equal :review, RenewalDecision.evaluate(BASE.merge(vendor_active: 1))
  end

  def test_inactive_vendor_denies
    assert_equal :deny, RenewalDecision.evaluate(BASE.merge(vendor_active: false))
  end

  def test_amount_must_fit_budget_but_can_equal_it
    assert_equal :deny, RenewalDecision.evaluate(BASE.merge(amount: 2_001))
    assert_equal :approve, RenewalDecision.evaluate(BASE.merge(amount: 2_000))
  end

  def test_risk_threshold_is_inclusive
    assert_equal :deny, RenewalDecision.evaluate(BASE.merge(risk_score: 80))
    assert_equal :approve, RenewalDecision.evaluate(BASE.merge(risk_score: 79))
  end

  def test_manager_approval_is_required_only_above_amount_ceiling
    assert_equal :approve, RenewalDecision.evaluate(BASE.merge(amount: 10_000, annual_budget_remaining: 10_000))
    assert_equal :review, RenewalDecision.evaluate(BASE.merge(amount: 10_001, annual_budget_remaining: 10_001))
    assert_equal :approve,
                 RenewalDecision.evaluate(BASE.merge(amount: 10_001, annual_budget_remaining: 10_001,
                                                     manager_approved: true))
  end

  def test_validation_precedes_deny_rules_and_input_is_not_mutated
    invalid_and_inactive = BASE.merge(vendor_active: false, amount: -1)
    snapshot = invalid_and_inactive.dup
    assert_equal :review, RenewalDecision.evaluate(invalid_and_inactive)
    assert_equal snapshot, invalid_and_inactive
  end
end
