# frozen_string_literal: true

require "digest"
require "json"
require_relative "report_selection"
require_relative "saved_report"

module Branchproof
  # Query recorded vector ownership without loading application or test code.
  class Impact
    def initialize(stdout:)
      @stdout = stdout
    end

    def call(argv)
      target, option, snapshot, format, *extra = argv
      unless option == "--snapshot" && snapshot && [nil, "--json"].include?(format) && extra.empty?
        raise ArgumentError, "expected impact PATH[:LINE] --snapshot FILE [--json]"
      end

      @selection = ReportSelection.new(focus: target)
      @data = SavedReport.read(snapshot)
      result = impact
      @stdout.puts(format ? JSON.generate(result) : text(result))
      result[:complete] ? 0 : 2
    end

    private

    def impact
      ids = @selection.matching_decision_ids(@data).to_set
      raise ArgumentError, "no matching decisions in snapshot" if ids.empty?

      vectors = @data.dig("observations", "vectors").select { |row| ids.include?(row["decision_id"]) }
      result_for(ids, vectors)
    end

    def result_for(ids, vectors)
      status = source_status(ids)
      tests = reaching_tests(owners(vectors), status == "current" && complete?)
      { schema: "branchproof.impact.v1", target: @selection.focus_label, source_status: status,
        complete: complete?, decision_ids: ids.to_a, reaching_tests: tests,
        witness_tests: witness_tests(tests, vectors, ids),
        unattributed_count: vectors.sum { |row| row["unattributed_count"].to_i } }
    end

    def witness_tests(tests, vectors, ids)
      pairs = witness_ids(ids)
      witnesses = owners(vectors.select { |row| pairs.include?(row["id"]) })
      tests.select { |test| witnesses.include?(test[:id]) }
    end

    def complete?
      baseline = @data.fetch("baseline")
      baseline["status"] == "PASSED" && baseline["finalized"] &&
        [@data, @data["observations"], @data["analysis"]].all? do |section|
          section && SavedReport::COMPLETENESS_FIELDS.all? { |key| section.dig("completeness", key) == true }
        end
    end

    def saved_digest(ids)
      inventory = @data.fetch("source_inventory")
      decision = inventory["decisions"].find { |row| ids.include?(row["id"]) }
      source = inventory["source_units"].find { |row| row["source_id"] == decision["source_id"] }
      source["digest"]
    end

    def source_status(ids)
      digest = saved_digest(ids)
      path = File.realpath(@selection.focus[:path])
      return "unavailable" unless digest && path.start_with?("#{File.realpath(".")}/") && File.file?(path)

      Digest::SHA256.file(path).hexdigest == digest ? "current" : "stale"
    rescue SystemCallError, IOError
      "unavailable"
    end

    def witness_ids(ids)
      decisions = Array(@data.dig("analysis", "decisions"))
      selected = decisions.select { |row| ids.include?(row["decision_id"]) }
      selected.flat_map { |row| row["condition_results"] }
              .select { |result| result["status"] == "PROVEN" }
              .flat_map { |result| Array(result["canonical_pair"]) }.to_set
    end

    def owners(vectors) = vectors.flat_map { |row| row["test_ids"] }.to_set

    def reaching_tests(ids, suggest)
      tests = @data.dig("observations", "tests").to_h { |test| [test["id"], test] }
      ids.sort.map do |id|
        test = tests.fetch(id)
        name = [test["class_name"], test["method_name"] || test["name"]].compact.join("#")
        { id: id, name: name.empty? ? id : name, rerun: suggest ? rerun(test) : nil }
      end
    end

    def rerun(test)
      return minitest_command(test) if test["adapter"] == "minitest"
      return unless test["adapter"] == "rspec"

      selector = test["example_id"]
      return unless %r{\A(?:\./)?spec/(?:[\w-]+/)*[\w-]+_spec\.rb\[\d+(?::\d+)*\]\z}.match?(selector)

      "bundle exec rspec '#{selector}'"
    end

    def minitest_command(test)
      location = @data.dig("run_metadata", "test_locations", test["id"])
      path = location&.fetch("relative_path", nil) || test.dig("source", "relative_path") || test["source_path"]
      return unless %r{\Atest/(?:[\w-]+/)*[\w-]+_test\.rb\z}.match?(path)

      "bundle exec ruby -Itest #{path}"
    end

    def text(result)
      lines = ["#{result[:target].dump} | source: #{result[:source_status]} | complete snapshot: #{result[:complete]}",
               "Observed reaching tests (#{result[:unattributed_count]} unattributed executions):"]
      lines << "  No attributed tests" if result[:reaching_tests].empty?
      lines.concat(test_lines(result))
      lines << "Historical evidence only. Other tests may also be affected."
    end

    def test_lines(result)
      witnesses = result[:witness_tests].to_h { |test| [test[:id], true] }
      result[:reaching_tests].each_with_object([]) do |test, lines|
        marker = witnesses[test[:id]] ? " [canonical witness]" : ""
        lines << "  #{test[:name].dump}#{marker}"
        lines << "    #{test[:rerun]}" if test[:rerun]
      end
    end
  end
end
