# frozen_string_literal: true

require_relative "payment_test"

# A dispute overrides an otherwise valid refund.
class PaymentTest
  def test_disputed_payment
    payment = Payment.new(paid: true, disputed: true)
    assert_equal :denied, payment.refund
  end
end
