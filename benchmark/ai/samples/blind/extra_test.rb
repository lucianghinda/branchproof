# frozen_string_literal: true

require "minitest/autorun"
require "renewal_decision"

# Frozen blind submission from the initial trial.
class RenewalDecisionExtraTest < Minitest::Test
  def application(overrides = {})
    { amount: 1_000, annual_budget_remaining: 2_000, manager_approved: false,
      vendor_active: true, risk_score: 10 }.merge(overrides)
  end

  def test_missing_each_required_key_returns_review
    %i[amount annual_budget_remaining manager_approved vendor_active risk_score].each do |key|
      assert_equal :review, RenewalDecision.evaluate(application.except(key)), "missing #{key}"
    end
  end

  def test_invalid_amount_and_budget_return_review
    [nil, "100", -1].each do |value|
      assert_equal :review, RenewalDecision.evaluate(application(amount: value))
      assert_equal :review, RenewalDecision.evaluate(application(annual_budget_remaining: value))
    end
  end

  def test_invalid_flags_and_risk_return_review
    [nil, 1, "true"].each do |value|
      assert_equal :review, RenewalDecision.evaluate(application(manager_approved: value))
      assert_equal :review, RenewalDecision.evaluate(application(vendor_active: value))
    end
    [nil, "10"].each do |value|
      assert_equal :review, RenewalDecision.evaluate(application(risk_score: value))
    end
  end

  def test_non_hash_returns_review
    assert_equal :review, RenewalDecision.evaluate(nil)
    assert_equal :review, RenewalDecision.evaluate([])
  end

  def test_inactive_vendor_denies
    assert_equal :deny, RenewalDecision.evaluate(application(vendor_active: false))
  end

  def test_amount_over_budget_denies_and_equal_budget_is_allowed
    assert_equal :deny, RenewalDecision.evaluate(application(amount: 2_001, annual_budget_remaining: 2_000))
    assert_equal :approve, RenewalDecision.evaluate(application(amount: 2_000, annual_budget_remaining: 2_000))
  end

  def test_risk_at_or_above_threshold_denies
    [80, 81].each do |score|
      assert_equal :deny, RenewalDecision.evaluate(application(risk_score: score))
    end
    assert_equal :approve, RenewalDecision.evaluate(application(risk_score: 79))
  end

  def test_amount_above_ceiling_requires_manager_approval
    assert_equal :review,
                 RenewalDecision.evaluate(application(amount: 10_001, annual_budget_remaining: 10_001,
                                                      manager_approved: false))
    assert_equal :approve,
                 RenewalDecision.evaluate(application(amount: 10_001, annual_budget_remaining: 10_001,
                                                      manager_approved: true))
  end

  def test_amount_at_ceiling_does_not_require_manager_approval
    assert_equal :approve, RenewalDecision.evaluate(application(amount: 10_000, annual_budget_remaining: 10_000))
  end

  def test_invalid_input_validation_precedes_deny_rules
    assert_equal :review, RenewalDecision.evaluate(application(amount: -1, vendor_active: false))
  end

  def test_input_hash_is_not_mutated
    input = application
    original = input.dup
    RenewalDecision.evaluate(input)
    assert_equal original, input
  end
end
