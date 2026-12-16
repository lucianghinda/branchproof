# frozen_string_literal: true

require "test_helper"

class TestMinimizerGreedy < Minitest::Test
  def test_gain_updates_preserve_order_and_pruning
    rng = Random.new(142)
    minimizer = Branchproof::Minimizer.new(analysis: {}, evidence: {}, limits: {})
    50.times do
      candidates = Array.new(45) { |i| [i.to_s, Array.new(8) { rng.rand(60) }.to_set] }.to_h
      target = candidates.values.reduce(:|)
      ids = candidates.keys.sort
      remaining = target.dup
      chosen = []
      until remaining.empty?
        best = ids.max_by { |id| (remaining & candidates[id]).size }
        chosen << best
        remaining.subtract(candidates[best])
      end
      chosen.sort.reverse_each do |id|
        chosen.delete(id) if candidates.values_at(*(chosen - [id])).reduce(Set.new, :|) == target
      end
      assert_equal chosen.sort, minimizer.send(:greedy, ids, candidates)
    end
  end
end
