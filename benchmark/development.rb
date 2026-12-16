# frozen_string_literal: true

require "json"
require "open3"
require "rbconfig"
require "tmpdir"

# Exercise the public CLI with a controlled change. Include process startup,
# Git reads and report parsing in wall time. No external checkout required.
CLI = File.expand_path("../exe/branchproof", __dir__)
TEST_FILE = "test/policy_test.rb"
SOURCE = "lib/policy.rb"

def measure(*args, expected: 0)
  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  out, err, status = Open3.capture3(RbConfig.ruby, CLI, *args, "--json")
  elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  raise "Unexpected exit: #{err} #{out[0, 400]}" unless status.exitstatus == expected

  data = JSON.parse(out)
  puts JSON.generate(command: args.first, seconds: elapsed.round(4), bytes: out.bytesize, exit_code: expected)
  data
end

def fixture
  Dir.mkdir("lib")
  Dir.mkdir("test")
  File.write(SOURCE, "def allowed?(age) = age > 18\n")
  system("git", "init", "-q", exception: true)
  system("git", "add", SOURCE, exception: true)
  system("git", "-c", "user.name=Trial", "-c", "user.email=trial@example.org", "commit", "-qm", "base", exception: true)
  File.write(SOURCE, "def allowed?(age) = age >= 18\n")
end

def write_test(age)
  File.write(TEST_FILE, <<~RUBY)
    require "minitest/autorun"
    require_relative "../lib/policy"
    class PolicyTest < Minitest::Test
      def test_age = assert allowed?(#{age})
    end
  RUBY
end

def replay
  args = ["regression", "--base", "HEAD", "--test", TEST_FILE]
  raise "unexpected positive" unless measure(*args, expected: 1)["status"] == "not_demonstrated"

  write_test(18)
  raise "missed boundary" unless measure(*args)["failures"] == ["PolicyTest#test_age"]

  write_test(17)
  raise "accepted failing test" unless measure(*args, expected: 2)["status"] == "inconclusive"
end

Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    fixture
    write_test(19)
    review = measure("review")
    raise "missed change" unless review.dig("findings", 0, "kind") == "boundary_changed"

    measure("check", SOURCE, "--test", TEST_FILE, "--save", "report.json")
    impact = measure("impact", "#{SOURCE}:1", "--snapshot", "report.json")
    raise "wrong impact" unless impact.fetch("reaching_tests").one? && impact.fetch("witness_tests").empty?

    replay
  end
end
