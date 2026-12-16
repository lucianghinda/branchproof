# frozen_string_literal: true

module Branchproof
  # The last evaluated operand supplies the value, including false and nil.
  # Project completed traces only. Selection never proves independence.
  class OperandSelection
    OPERATORS = { "or" => "||", "and" => "&&" }.freeze

    def self.describe(selection)
      positions = selection.fetch(:selected).join(", ")
      counts = selection.fetch(:counts).join(", ")
      "Selected operands #{positions} of #{selection.fetch(:total)}. Counts by position #{counts}. " \
        "#{selection.fetch(:guidance)}"
    end

    def initialize(decision)
      @decision = decision
      @leaves = decision.fetch(:conditions, [])
      @type = decision[:tree][:type].to_s if decision[:tree].is_a?(Hash)
      @operator = OPERATORS[@type]
      @stop = @operator == "||"
    end

    def summarize(vectors)
      return if vectors.empty? || !@operator || @leaves.size < 2
      return unless flat_chain? && symbolic_operators?

      collect(vectors)
    end

    private

    def collect(vectors)
      counts = Array.new(@leaves.size, 0)
      terminal = []
      vectors.each do |vector|
        index = selected_index(vector)
        return nil unless index

        counts[index] += vector[:count]
        terminal << vector[:outcome] if index == @leaves.size - 1
      end
      result(counts, vectors.map { |vector| vector[:outcome] }, terminal)
    end

    # Only accept a left-associated chain of atoms in source order.
    def flat_chain?
      node = @decision[:tree]
      (@leaves.size - 1).downto(1) do |index|
        return false unless node.is_a?(Hash) && node[:type].to_s == @type && atom?(node[:right], index)

        node = node[:left]
      end
      atom?(node, 0)
    end

    def atom?(node, index)
      node.is_a?(Hash) && node[:type].to_s == "atom" && node[:index] == index
    end

    # The inventory normalizes keyword and symbolic operators to the same tree.
    # Inspect only the gaps between saved source spans, never the operand text.
    def symbolic_operators?
      return false unless spans?

      @leaves.each_cons(2).all? do |left, right|
        start = left[:byte_start] + left[:byte_length]
        gap = @decision[:expression].byteslice(start - @decision[:byte_start], right[:byte_start] - start)
        gap.to_s.strip == @operator
      end
    end

    def spans?
      return false unless @decision[:byte_start].is_a?(Integer)

      @leaves.each_with_index.all? { |leaf, index| valid_span?(leaf, index) }
    end

    def valid_span?(leaf, index)
      start = leaf[:byte_start]
      length = leaf[:byte_length]
      return false unless leaf[:index] == index && start.is_a?(Integer) && length.is_a?(Integer)

      offset = start - @decision[:byte_start]
      offset >= 0 && length.positive? && offset + length <= @decision[:expression].bytesize
    end

    def selected_index(vector)
      values = vector[:values]
      return unless values.size == @leaves.size && vector[:count].to_i.positive?

      index = values.index(@stop) || (values.size - 1)
      return unless values[index] == vector[:outcome] && valid_trace?(values, index)

      index
    end

    def valid_trace?(values, index)
      return false if values[index].nil?

      values.each_with_index.all? { |value, i| i <= index ? !value.nil? : value.nil? }
    end

    def result(counts, outcomes, terminal)
      positions = (1..counts.size).to_a
      selected, unseen = positions.partition { |position| counts[position - 1].positive? }
      { operator: @operator, total: counts.size, selected: selected, unseen: unseen, counts: counts,
        outcomes: [false, true] & outcomes, terminal_outcomes: [false, true] & terminal,
        guidance: [("Unseen positions #{unseen.join(", ")}." if unseen.any?), guidance(outcomes)].compact.join(" ") }
    end

    def guidance(outcomes)
      fixed = @leaves.any? { |leaf| !leaf[:literal_truth].nil? }
      return "A literal has fixed truthiness and cannot toggle independently." if fixed
      return "Operand selection alone does not prove Boolean independence." unless outcomes.all?(@stop)

      target = @stop ? "all-false" : "all-true"
      observed = @stop ? "truthy" : "falsy"
      "Only #{observed} results observed. MC/DC needs an #{target} case. " \
        "Check whether the contract allows it before adding a test."
    end
  end
end
