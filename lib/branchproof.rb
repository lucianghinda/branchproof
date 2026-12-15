# frozen_string_literal: true

require_relative "branchproof/version"
require_relative "branchproof/records"
require_relative "branchproof/limits"

# Public namespace for source inventory and one-run MC/DC reporting.
module Branchproof
  class Error < StandardError; end
  autoload :Source, "branchproof/source"
  autoload :Project, "branchproof/project"
  autoload :Configuration, "branchproof/configuration"
  autoload :CoveragePolicy, "branchproof/coverage_policy"
  autoload :CoverageSummary, "branchproof/coverage_summary"
  autoload :ReportSelection, "branchproof/report_selection"
  autoload :CLI, "branchproof/cli"
  autoload :Doctor, "branchproof/doctor"
  autoload :Instrumenter, "branchproof/instrumenter"
  autoload :Loader, "branchproof/loader"
  autoload :Runtime, "branchproof/runtime"
  autoload :MinitestAdapter, "branchproof/minitest_adapter"
  autoload :RSpecAdapter, "branchproof/rspec_adapter"
  autoload :Evidence, "branchproof/evidence"
  autoload :Analyzer, "branchproof/analyzer"
  autoload :Constraints, "branchproof/constraints"
  autoload :DecisionTable, "branchproof/decision_table"
  autoload :Minimizer, "branchproof/minimizer"
  autoload :Report, "branchproof/report"
  autoload :CoverageIndex, "branchproof/coverage_index"
  autoload :FocusedReport, "branchproof/focused_report"
  autoload :SummaryRanking, "branchproof/summary_ranking"
  autoload :SummaryReport, "branchproof/summary_report"
  autoload :HtmlReport, "branchproof/html_report"
  autoload :GithubReport, "branchproof/github_report"
  autoload :SavedReport, "branchproof/saved_report"
  autoload :Comparison, "branchproof/comparison"
  autoload :Collation, "branchproof/collation"
  autoload :CollationManifest, "branchproof/collation_manifest"
  autoload :ComparisonReport, "branchproof/comparison_report"
  autoload :ChangedScope, "branchproof/changed_scope"
  autoload :GitChanges, "branchproof/git_changes"
  autoload :ChangedDecisionMap, "branchproof/changed_decision_map"
  autoload :ChangedCoverage, "branchproof/changed_coverage"
  autoload :Worker, "branchproof/worker"
end

MCDC = Branchproof unless defined?(MCDC)
