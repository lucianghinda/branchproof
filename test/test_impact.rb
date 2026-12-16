# frozen_string_literal: true

require "test_helper"
require "branchproof/impact"
require "tmpdir"
require "digest"
require "stringio"

class TestImpact < Minitest::Test
  def setup
    @source = "raise 'must not execute'\na &&\n  b\nc\n"
    @tests = [
      { id: "a", adapter: "rspec", name: "allowed", example_id: "./spec/access_spec.rb[1:2]" },
      { id: "b", adapter: "minitest", name: "test_denied", source: { relative_path: "test/access_test.rb" } },
      { id: "c", adapter: "rspec", name: "other", example_id: "--require=oops" }
    ]
    @complete = { observation: true, attribution: true, analysis: true }
    @snapshot = snapshot
  end

  def test_line_selects_multiline_decision_and_scopes_witnesses
    query("./access.rb:3") do |result|
      assert_equal "current", result["source_status"]
      assert_equal(%w[a b c], result["reaching_tests"].map { |test| test["id"] })
      assert_equal(%w[a b], result["witness_tests"].map { |test| test["id"] })
      assert_equal 2, result["unattributed_count"]
      assert_equal "bundle exec rspec './spec/access_spec.rb[1:2]'", result["reaching_tests"][0]["rerun"]
      assert_equal "bundle exec ruby -Itest test/access_test.rb", result["reaching_tests"][1]["rerun"]
      assert_nil result["reaching_tests"][2]["rerun"]
    end
  end

  def test_file_aggregates_without_double_counting
    query("access.rb") do |result|
      assert_equal(%w[a b c], result["witness_tests"].map { |test| test["id"] })
      assert_equal 3, result["reaching_tests"].size
    end
  end

  def test_stale_and_missing_sources_keep_historical_evidence
    @source = "different"
    query("access.rb") do |result|
      assert_equal "stale", result["source_status"]
      assert_equal 3, result["reaching_tests"].size
      assert_nil result["reaching_tests"].first["rerun"]
    end
    @source = nil
    query("access.rb") { |result| assert_equal "unavailable", result["source_status"] }
  end

  def test_unsafe_selectors_are_never_suggested
    @tests[0][:example_id] = "./spec/o'ops_spec.rb[1:2]"
    @tests[1][:source][:relative_path] = "test/../../bad_test.rb"
    query("access.rb") { |result| assert_empty(result["reaching_tests"].filter_map { |test| test["rerun"] }) }
  end

  def test_invalid_queries_and_incomplete_evidence
    assert_raises(ArgumentError) { command.call(%w[access.rb]) }
    assert_raises(ArgumentError) { query("../access.rb") }
    assert_raises(ArgumentError) { query("access.rb:1") }
    @complete[:attribution] = false
    query("access.rb", status: 2) { |result| refute result["complete"] }
  end

  def test_terminal_distinguishes_unattributed_from_no_observations
    @snapshot[:observations][:vectors].each { |vector| vector[:test_ids] = [] }
    query("access.rb") do
      assert_equal 0, command.call(%w[access.rb --snapshot snapshot.json])
      assert_includes @output.string, "No attributed tests"
      assert_includes @output.string, "2 unattributed"
    end
  end

  def test_failed_run_does_not_suggest_a_rerun_subset
    @snapshot[:baseline][:status] = "FAILED"
    query("access.rb", status: 2) do |result|
      assert_nil result["reaching_tests"].first["rerun"]
    end
  end

  private

  def command
    @output = StringIO.new
    Branchproof::Impact.new(stdout: @output)
  end

  def query(target, status: 0)
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        File.write("access.rb", @source) if @source
        File.write("snapshot.json", JSON.generate(@snapshot))
        assert_equal status, command.call([target, "--snapshot", "snapshot.json", "--json"])
        yield JSON.parse(@output.string)
      end
    end
  end

  def snapshot
    { schema_version: "1.0", tool_version: "0.13.1", criterion_version: "masking_occurrence_v1",
      runtime: "ruby", run_ids: ["run"], minima: [], metrics: {}, diagnostics: [], completeness: @complete,
      source_inventory: { source_units: [{ source_id: "s", relative_path: "access.rb", digest: Digest::SHA256.hexdigest(@source) }],
                          decisions: decisions },
      baseline: { status: "PASSED", finalized: true },
      observations: { tests: @tests, vectors: vectors, completeness: @complete },
      analysis: { decisions: analysis, completeness: @complete } }
  end

  def decisions
    [{ id: "first", source_id: "s", expression: "a &&\n  b", line: 2,
       conditions: [{ id: "x", index: 0 }, { id: "y", index: 1 }] },
     { id: "second", source_id: "s", expression: "c", line: 4, conditions: [{ id: "z", index: 0 }] }]
  end

  def vectors
    [{ id: "1", decision_id: "first", values: [true, true], outcome: true, test_ids: ["a"] },
     { id: "2", decision_id: "first", values: [false, nil], outcome: false, test_ids: ["b"] },
     { id: "3", decision_id: "first", values: [true, false], outcome: false, test_ids: ["c"], unattributed_count: 2 },
     { id: "4", decision_id: "second", values: [true], outcome: true, test_ids: ["c"] },
     { id: "5", decision_id: "second", values: [false], outcome: false, test_ids: ["a"] }]
  end

  def analysis
    [{ decision_id: "first", condition_results: [{ condition_id: "x", status: "PROVEN", canonical_pair: %w[1 2] },
                                                 { condition_id: "y", status: "NOT_PROVEN" }] },
     { decision_id: "second", condition_results: [{ condition_id: "z", status: "PROVEN", canonical_pair: %w[4 5] }] }]
  end
end
