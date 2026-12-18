# frozen_string_literal: true

require "coverage"

Coverage.start(lines: true, branches: true)
require_relative "test/payment_test"

Minitest.after_run do
  data = Coverage.result.fetch(File.expand_path("lib/payment.rb"))
  lines = data.fetch(:lines).compact
  branches = data.fetch(:branches).values.flat_map(&:values)
  puts "lib/payment.rb"
  puts "  Lines     #{lines.count(&:positive?)}/#{lines.size}"
  puts "  Branches  #{branches.count(&:positive?)}/#{branches.size}"
end
