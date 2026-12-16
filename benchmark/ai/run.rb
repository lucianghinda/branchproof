# frozen_string_literal: true

require "json"
require "open3"
require "rbconfig"
require "tmpdir"

MUTATIONS = {
  "risk at threshold" => ["risk_score >= 80", "risk_score > 80"],
  "approval required" => ["return :review if amount >", "return :approve if amount >"],
  "amount at ceiling" => ["amount > 10_000", "amount >= 10_000"],
  "budget equality" => ["amount > budget", "amount >= budget"],
  "inactive vendor" => ["return :deny unless vendor_active", "return :approve unless vendor_active"],
  "negative budget" => ["amount.negative? || budget.negative?", "amount.negative?"]
}.freeze
SOURCE = File.read(File.join(__dir__, "lib", "renewal_decision.rb")).freeze
METRICS = %w[INPUT_TOKENS OUTPUT_TOKENS AUTHOR_SECONDS MEANINGFUL_ASSERTIONS].freeze

def run_suite(files, source)
  Dir.mktmpdir("branchproof-ai") do |dir|
    File.write(File.join(dir, "renewal_decision.rb"), source)
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    command = [RbConfig.ruby, "-I", dir, "-e", "ARGV.each { |file| require file }", *files]
    stdout, stderr, status = Open3.capture3(*command, chdir: dir)
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
    summarize(stdout, stderr, status).merge(seconds: elapsed.round(4))
  end
end

def summarize(stdout, stderr, status)
  match = stdout.match(/^(\d+) runs, (\d+) assertions, (\d+) failures, (\d+) errors, (\d+) skips/)
  abort "Invalid Minitest run: #{stdout}#{stderr}" unless match

  runs, assertions, failures, errors, skips = match.captures.map(&:to_i)
  abort "Empty, skipped or errored run" unless runs.positive? && assertions.positive? && (errors + skips).zero?
  abort "Unexpected subprocess status" unless status.success? == failures.zero?

  { runs: runs, assertions: assertions, failures: failures }
end

def score(files, baseline)
  MUTATIONS.map do |scenario, (from, to)|
    abort "Mutation no longer unique: #{scenario}" unless SOURCE.scan(from).one?

    result = run_suite(files, SOURCE.sub(from, to))
    abort "Test population changed" unless result[:runs] == baseline[:runs]

    result.merge(scenario: scenario, killed: result[:failures].positive?)
  end
end

files = Dir[File.join(File.expand_path(ARGV.fetch(0, File.join(__dir__, "test"))), "*_test.rb")]
abort "No *_test.rb files found" if files.empty?

starter = File.join(__dir__, "test", "starter_test.rb")
files.reject! { |path| File.basename(path) == "starter_test.rb" }
files.unshift(starter)
baseline = run_suite(files, SOURCE)
abort "Baseline failed: #{baseline.inspect}" unless baseline[:failures].zero?

results = score(files, baseline)
metrics = METRICS.to_h do |name|
  value = ENV.fetch(name, nil)
  [name.downcase, value&.match?(/\A\d+\z/) ? value.to_i : "unknown"]
end
puts JSON.pretty_generate(baseline: baseline, mutations: results, reported_metrics: metrics,
                          survivors: results.reject { |row| row[:killed] }.map { |row| row[:scenario] })
