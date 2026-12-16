# frozen_string_literal: true

module Branchproof
  # Prove closure only when both runs measured the same obligations.
  class Verification
    SELECTION = %w[framework project_kind source_patterns exclude_patterns test_patterns runner_args
                   limits reachability load_paths].freeze

    def initialize(before, after)
      @before = before
      @after = after
    end

    def call
      validate!
      left = obligations(@before)
      right = obligations(@after)
      closed = left.keys - right.keys
      { status: verdict(closed, right), closed: closed, remaining: right.keys,
        regressed: regressions(left, right), unsupported: @after.ranking.unsupported_count }
    end

    private

    def verdict(closed, right)
      return "unresolved" if closed.empty? || right.any?
      return "unresolved" unless Report.from_document(document: @after.data).exit_code.zero?

      "verified"
    end

    def regressions(left, right)
      right.keys.select { |id| (right.fetch(id) - left.fetch(id, [])).any? }
    end

    def validate!
      [@before, @after].each { |report| validate_run!(report) }
      raise ArgumentError, "source or selection changed" unless identity(@before.data) == identity(@after.data)

      validate_population!
    end

    def validate_population!
      raise ArgumentError, "test files were removed" unless (files(@before) - files(@after)).empty?
      raise ArgumentError, "tests were removed" unless (tests(@before) - tests(@after)).empty?
    end

    def validate_run!(report)
      raise ArgumentError, "verification requires two complete runs" unless report.complete?
      raise ArgumentError, "verification requires no skips" unless report.data.dig("baseline", "skipped_tests").eql?(0)
      raise ArgumentError, "missing test selection" if files(report).empty? || tests(report).empty?

      raise ArgumentError, "missing source digests" unless sources_identified?(report)
    end

    def sources_identified?(report)
      units = report.data.dig("source_inventory", "source_units")
      units.is_a?(Array) && units.any? && units.all? { |unit| unit["relative_path"] && unit["digest"] }
    end

    def files(report)
      Array(report.data.dig("run_metadata", "test_files"))
    end

    def tests(report)
      Array(report.data.dig("baseline", "tests")).map { |test| test.fetch("id") }
    end

    def identity(data)
      inventory = data.fetch("source_inventory")
      [data.values_at("tool_version", "criterion_version"), data.fetch("run_metadata").slice(*SELECTION),
       data.dig("coverage_policy", "minimum"), data.dig("changed_coverage_policy", "minimum_changed"),
       data["changed_scope"]&.slice("base_commit", "decision_ids"),
       inventory.fetch("source_units").map { |file| file.values_at("relative_path", "digest") }.sort,
       inventory.fetch("decisions").map { |row| row.values_at("id", "support_status") }.sort]
    end

    def obligations(report)
      report.ranking.gaps.to_h { |decision| [decision.id, missing_obligations(decision)] }
    end

    def missing_obligations(decision)
      missing = decision.missing_rules.map { |rule| rule[:conditions] }
      missing.concat(decision.unproven_conditions.map { |condition| condition[:id] })
      missing.concat(decision.missing_alternatives.map { |alternative| alternative[:id] })
      missing << :unexecuted if decision.unexecuted
      missing
    end
  end
end
