# frozen_string_literal: true

module Branchproof
  # Read-only projection. Always keep the original snapshot for verification.
  class AgentReport
    LIMIT = 5
    attr_reader :data, :ranking

    def initialize(data)
      @data = data
      @scope = data["changed_scope"]
      @ranking = SummaryRanking.new(document: @scope ? changed_document : data)
      @tests = Array(data.dig("baseline", "tests")).to_h do |test|
        [test["id"], [test["class_name"], test["name"]].compact.join("#")]
      end
    end

    def complete?
      baseline = data.fetch("baseline")
      baseline["status"] == "PASSED" && baseline["finalized"] == true &&
        ranking.available? && SavedReport::COMPLETENESS_FIELDS.all? { |key| data.dig("completeness", key) == true }
    end

    def to_h(top: LIMIT, focus: nil)
      rows = focus ? [find(focus)] : ranking.gaps
      overview.merge(total_gaps: ranking.gaps.size, gaps: rows.first(top).map { |decision| project(decision) })
    end

    def overview
      counts = data["baseline"].slice("status", "executed_tests", "failed_tests", "skipped_tests")
      { schema: "branchproof.agent.v1", complete: complete?, baseline: counts,
        scope: @scope ? @scope.slice("base_commit", "status") : { "status" => "all" },
        unsupported: ranking.unsupported_count, diagnostics: diagnostics,
        policy: data.dig("coverage_policy", "status"), changed_policy: data.dig("changed_coverage_policy", "status") }
    end

    private

    # Filter before building the index. The saved document keeps the complete run.
    def changed_document
      ids = @scope.fetch("decision_ids").to_set
      selected = data.dup
      { "source_inventory" => %w[decisions id], "analysis" => %w[decisions decision_id],
        "observations" => %w[vectors decision_id] }.each do |section, (key, id)|
        next unless data[section]

        selected[section] = filter_records(data[section], ids, key, id)
      end
      selected
    end

    def filter_records(section, ids, key, id)
      section.merge(key => section.fetch(key).select { |row| ids.include?(row[id]) })
    end

    def diagnostics
      data.fetch("diagnostics").first(LIMIT).map do |row|
        { code: row["code"], message: text(row["message"]) }
      end
    end

    def find(prefix)
      matches = ranking.decisions.select { |decision| decision.id.start_with?(prefix) }
      raise ArgumentError, "unknown decision ID" if matches.empty?
      raise ArgumentError, "ambiguous decision ID" if matches.size > 1

      matches.first
    end

    def project(decision)
      row = details(decision)
      row[:operand_selection] = decision.operand_selection if decision.operand_selection
      row
    end

    def details(decision)
      { id: decision.id, file: decision.relative_path, line: decision.line, expression: text(decision.expression),
        unexecuted: decision.unexecuted, summary: SummaryReport.gap_summary(decision),
        conditions: expressions(decision.conditions, 20), unproven: expressions(decision.unproven_conditions),
        missing_cases: cases(decision), missing_alternatives: expressions(decision.missing_alternatives),
        feasibility: "unknown", reaching_tests: reaching_tests(decision) }
    end

    def reaching_tests(decision)
      decision.test_ids.first(LIMIT).map { |id| text(@tests[id] || id) }
    end

    def expressions(rows, limit = LIMIT)
      rows.first(limit).map { |row| text(row[:expression]) }
    end

    def cases(decision)
      decision.missing_rules.first(LIMIT).map { |rule| rule.slice(:conditions, :outcome) }
    end

    def text(value)
      value.to_s[0, 240]
    end
  end
end
