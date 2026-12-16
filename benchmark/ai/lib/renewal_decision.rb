# frozen_string_literal: true

# A single decision sequence shared by both writers and every mutation.
module RenewalDecision
  REQUIRED_KEYS = %i[amount annual_budget_remaining manager_approved vendor_active risk_score].freeze

  # rubocop:disable-next Metrics/MethodLength, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/AbcSize
  def self.evaluate(application)
    return :review unless application.is_a?(Hash) && (REQUIRED_KEYS - application.keys).empty?

    amount = application[:amount]
    budget = application[:annual_budget_remaining]
    manager_approved = application[:manager_approved]
    vendor_active = application[:vendor_active]
    risk_score = application[:risk_score]
    return :review unless amount.is_a?(Numeric) && budget.is_a?(Numeric) && risk_score.is_a?(Numeric)
    return :review if amount.negative? || budget.negative?
    return :review unless [true, false].include?(manager_approved) && [true, false].include?(vendor_active)
    return :deny unless vendor_active
    return :deny if amount > budget || risk_score >= 80
    return :review if amount > 10_000 && !manager_approved

    :approve
  end
end
