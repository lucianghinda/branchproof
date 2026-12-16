# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "stringio"
require "json"

class TestOperandSelection < Minitest::Test
  def test_selection_is_separate_from_boolean_proof
    with_snapshot do |report, rows|
      row = rows.fetch("a || b || c")
      evidence = row.fetch("operand_selection")
      assert_equal "||", evidence["operator"]
      assert_equal [1, 2, 3], evidence["selected"]
      assert_equal [1, 1, 1], evidence["counts"]
      assert_empty evidence["unseen"]
      assert_equal [true], evidence["outcomes"]
      assert_equal [true], evidence["terminal_outcomes"]
      assert_match(/all-false/, evidence["guidance"])
      assert_equal %w[a b c], row["unproven"]
      assert_equal "unknown", row["feasibility"]
      text = cli("explain", row["id"], "run.json")
      assert_includes text, "Selected operands 1, 2, 3 of 3"
      assert_includes text, "Counts by position 1, 1, 1"
      assert_includes text, "Only truthy results"
      assert_includes cli("gaps", "run.json", "--top", "50"), "all-false"
      assert_includes cli("report", "run.json", "--view", "summary", "--level", "2", "--top", "50"), "all-false"
      assert_equal row, JSON.parse(cli("explain", row["id"], "run.json", "--json")).fetch("gaps").first
      refute_includes File.read("run.json"), "operand_selection"
      assert_equal report, JSON.parse(File.read("run.json"))
      assert_equal "unresolved", JSON.parse(cli("verify", "run.json", "run.json", "--json", expected: 1))["status"]
    end
  end

  def test_false_terminal_skips_and_unattributed_executions
    with_snapshot do |_report, rows|
      disjunction = rows.fetch("a || b").fetch("operand_selection")
      assert_equal [2], disjunction["selected"]
      assert_equal [1], disjunction["unseen"]
      assert_equal [false], disjunction["terminal_outcomes"]
      conjunction = rows.fetch("a && b && c").fetch("operand_selection")
      assert_equal [1, 3], conjunction["selected"]
      assert_equal [2], conjunction["unseen"]
      assert_equal [false], conjunction["outcomes"]
      assert_match(/all-true/, conjunction["guidance"])
      assert_equal [1, 0], rows.fetch("value || other").dig("operand_selection", "counts")
      assert_match(/Only falsy results/, conjunction["guidance"])
      assert_match(/literal/, rows.fetch("a || false").dig("operand_selection", "guidance"))
      assert_equal [2, 0], rows.fetch('a || "λ||" + b').dig("operand_selection", "counts")
      assert_equal [1, 0], rows.fetch('"λ||" + b || a').dig("operand_selection", "counts")
    end
  end

  def test_skip_predicates_mixed_trees_keywords_and_unexecuted_chains
    with_snapshot do |_report, rows|
      ["a || c", "a && b || c", "a or b", "a || d", "a || []", "a", "!a || b"].each do |expression|
        refute rows.fetch(expression).key?("operand_selection"), expression
      end
    end
  end

  def test_incomplete_metadata_and_inconsistent_traces_have_no_projection
    with_snapshot do |report, rows|
      id = rows.fetch("a || b || c")["id"]
      row = report.dig("source_inventory", "decisions").find { |item| item["id"] == id }
      vectors = report.dig("observations", "vectors").select { |item| item["decision_id"] == id }
      assert_equal 3, vectors.size
      vector = vectors.last
      [[row["conditions"].first, "byte_start", nil], [row, "tree", "unknown"], [row["tree"], "right", nil],
       [row, "byte_start", nil], [row, "byte_start", 2**100], [vector, "count", 0], [vector, "values", [true, false, nil]],
       [vector, "outcome", false]].each do |object, key, value|
        original = object[key]
        object[key] = value
        refute Branchproof::CoverageIndex.new(document: report).operand_selections.key?(id), key
        object[key] = original
      end
    end
  end

  def test_fully_proven_chain_with_falsy_terminal_and_an_aborted_call
    with_snapshot do |report, rows|
      expression = "a || b.call"
      refute rows.key?(expression)
      row = report.dig("source_inventory", "decisions").find { |decision| decision["expression"] == expression }
      id = row.fetch("id")
      assert_equal 1, report.dig("observations", "abort_counts", id)
      result = JSON.parse(cli("explain", id, "run.json", "--json")).fetch("gaps").first
      assert_empty result.fetch("unproven")
      assert_equal [1, 2], result.dig("operand_selection", "counts")
      assert_equal [false, true], result.dig("operand_selection", "terminal_outcomes")
    end
  end

  private

  def cli(*args, expected: 0)
    output = StringIO.new
    error = StringIO.new
    code = Branchproof::CLI.new(stdout: output, stderr: error).call(args)
    assert_equal expected, code, error.string
    output.string
  end

  def with_snapshot
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        File.write("values.rb", <<~RUBY)
          value = :first
          other = :second
          PICK = value || other
          def pick(a,b,c) = a || b || c
          def either(a,b) = a || b
          def both(a,b,c) = a && b && c
          def predicate(a,c) = (a || c) ? :yes : :no
          def mixed(a,b,c) = a && b || c
          def keyword(a,b) = (a or b)
          def unused(a,d) = a || d
          def literal(a) = a || []
          def guard(a) = a || raise
          def negated(a,b) = !a || b
          def constant(a) = a || false
          def concat(a,b) = a || "λ||" + b
          def label(a,b) = "λ||" + b || a
          def lazy(a,b) = a || b.call
        RUBY
        File.write("values_test.rb", <<~RUBY)
          require "minitest/autorun"
          require_relative "values"
          class ValuesTest < Minitest::Test
            def test_paths
              assert_equal :x, pick(:x, nil, nil)
              assert_equal :y, pick(false, :y, nil)
              assert_equal :z, pick(nil, nil, :z)
              assert_nil either(false, nil)
              assert_nil both(nil, true, true)
              assert_equal false, both(true, true, false)
              assert_equal :yes, predicate(true, false)
              assert mixed(true, true, nil)
              assert keyword(true, nil)
              assert literal(true)
              assert guard(true)
              assert negated(false, true)
              refute constant(false)
              2.times { assert concat(true, "value") }
              assert label(false, "value")
              assert lazy(true, -> { raise })
              assert lazy(nil, -> { :ok })
              assert_nil lazy(false, -> {})
              assert_raises(RuntimeError) { lazy(nil, -> { raise }) }
            end
          end
        RUBY
        result = JSON.parse(cli("check", "values.rb", "--test", "values_test.rb", "--top", "50", "--json", "--save", "run.json"))
        assert_equal result, JSON.parse(cli("gaps", "run.json", "--top", "50", "--json"))
        yield JSON.parse(File.read("run.json")), result["gaps"].to_h { |row| [row["expression"], row] }
      end
    end
  end
end
