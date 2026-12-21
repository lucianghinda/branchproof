# frozen_string_literal: true

Payment = Struct.new(:paid, :refunded, :disputed, keyword_init: true) do
  def refundable?
    paid && !refunded && !disputed
  end

  def refund
    refundable? ? :issued : :denied
  end
end
