# frozen_string_literal: true

require "fileutils"
require "tmpdir"
require "rbconfig"

root = File.expand_path("../..", __dir__)
workspace = File.join(root, "tmp/demos")
FileUtils.mkdir_p(workspace)
%w[access.rb access_test.rb suspension_test.rb].each do |name|
  FileUtils.cp(File.join(__dir__, name), workspace)
end

# Use the checkout's bundle even after the tape changes into its sample project.
environment = { "BUNDLE_GEMFILE" => File.join(root, "Gemfile") }
names = %w[mcdc decision-table refund walkthrough agent]
abort "Choose from #{names.join(", ")}" unless (ARGV - names).empty?
(ARGV.empty? ? names : ARGV).each do |name|
  Dir.mktmpdir("payment-", workspace) do |dir|
    if %w[refund walkthrough agent].include?(name)
      system(RbConfig.ruby, File.join(__dir__, "refund/prepare.rb"), chdir: dir, exception: true)
      environment["PAYMENT_DEMO"] = dir
    end
    abort "Recording failed: #{name}" unless system(environment, "vhs", "docs/demos/#{name}.tape", chdir: root)
  end
end
