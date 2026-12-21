# frozen_string_literal: true

require "minitest/autorun"
require_relative "../lib/payment"

# The original refund scenarios.
class PaymentTest < Minitest::Test
  def test_paid
    assert_equal :issued, Payment.new(paid: true).refund
  end

  def test_unpaid
    assert_equal :denied, Payment.new(paid: false).refund
  end

  def test_already_refunded
    assert_equal :denied, Payment.new(paid: true, refunded: true).refund
  end
end
