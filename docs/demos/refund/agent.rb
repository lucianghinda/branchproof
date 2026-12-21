# frozen_string_literal: true

require "json"
require "open3"
require "fileutils"

# A deterministic client for this fixture. The refund rule comes from the developer.
def query(*args)
  puts "$ bundle exec branchproof #{args.join(" ")} --json"
  output, errors, status = Open3.capture3("bundle", "exec", "branchproof", *args, "--json")
  abort errors unless status.success?

  JSON.parse(output)
end

def inspect_change
  change = query("review").fetch("findings").first
  puts JSON.pretty_generate(change.slice("method", "kind", "added"))
  report = query("check", "--save", "before.json")
  gap = report.fetch("gaps").first
  puts JSON.pretty_generate(gap.slice("expression", "unproven", "feasibility"))
  abort "Unexpected gap" unless report["complete"] && gap["unproven"] == ["disputed"]

  show_tests(gap)
end

def show_tests(gap)
  impact = query("impact", "#{gap.fetch("file")}:#{gap.fetch("line")}", "--snapshot", "before.json")
  puts(impact.fetch("reaching_tests").map { |test| test.fetch("name") })
end

def replay
  FileUtils.cp("dispute.rb", "test/dispute_test.rb")
  result = query("regression", "--base", "HEAD", "--test", "test/dispute_test.rb")
  puts JSON.pretty_generate(result.slice("status", "failures"))
  query("check", "--save", "after.json")
  verdict = query("verify", "before.json", "after.json")
  puts JSON.pretty_generate(verdict.slice("status", "remaining", "regressed"))
  abort "Expected one closed gap" unless verdict.fetch("closed").one?
end

$stdout.sync = true
case ARGV.first
when "inspect" then inspect_change
when "replay" then replay
else abort "Choose inspect or replay"
end
