# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "stringio"
require "json"

class TestRegression < Minitest::Test
  def project(old = "n > 10")
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        FileUtils.mkdir_p(%w[lib test spec])
        File.write("lib/rule.rb", "def allowed(n) = #{old}\n")
        system("git", "init", "-q", exception: true)
        system("git", "add", "lib", exception: true)
        system("git", "-c", "user.name=Test", "-c", "user.email=test@example.org", "commit", "-qm", "base", exception: true)
        File.write("lib/rule.rb", "def allowed(n) = n >= 10\n")
        File.write("test/rule_test.rb", <<~RUBY)
          require "minitest/autorun"
          require_relative "../lib/rule"
          class RuleTest < Minitest::Test
            def test_limit
              File.write("side-effect", "test")
              assert allowed(10)
            end
          end
        RUBY
        yield
      end
    end
  end

  def replay(code, path = "test/rule_test.rb")
    out = StringIO.new
    err = StringIO.new
    actual = Branchproof::CLI.new(stdout: out, stderr: err).call(["regression", "--base", "HEAD", "--test", path, "--json"])
    assert_equal code, actual, err.string + out.string
    JSON.parse(out.string)
  end

  def test_same_untracked_test_catches_old_boundary_without_changing_checkout
    project do
      result = replay(0)
      assert_equal "branchproof.regression.v1", result["schema"]
      assert_equal "demonstrated", result["status"]
      assert_equal ["RuleTest#test_limit"], result["failures"]
      refute_path_exists "side-effect"
      assert_equal "def allowed(n) = n >= 10\n", File.read("lib/rule.rb")
    end
  end

  def test_already_passed
    project("n > 9") { assert_equal "not_demonstrated", replay(1)["status"] }
  end

  def test_missing_api_and_boot_failure_are_inconclusive
    ["undefined_api(n)", "true\nraise 'boot'"].each do |old|
      project(old) { assert_equal "inconclusive", replay(2)["status"] }
    end
  end

  def test_current_failure_or_skip_cannot_prove_regression
    ["refute allowed(10)", "skip", "exit 0"].each do |body|
      project do
        File.write("test/rule_test.rb", File.read("test/rule_test.rb").sub("assert allowed(10)", body))
        assert_equal "inconclusive", replay(2)["status"]
      end
    end
  end

  def test_rspec_assertion
    project do
      File.write("spec/rule_spec.rb", <<~RUBY)
        require_relative "../lib/rule"
        RSpec.describe "rule" do
          it("includes the boundary") { expect(allowed(10)).to be(true) }
        end
      RUBY
      assert_equal "demonstrated", replay(0, "spec/rule_spec.rb")["status"]
    end
  end

  def test_cli_help
    %w[regression review impact].each do |command|
      out = StringIO.new
      assert_equal 0, Branchproof::CLI.new(stdout: out, stderr: StringIO.new).call([command, "--help"])
      assert_includes out.string, "branchproof #{command} "
    end
  end

  def test_same_directory_name_is_used_for_both_runs
    project("n > 9") do
      path = "test/rule_test.rb"
      File.write(path, File.read(path).sub("assert allowed(10)", 'assert allowed(10) && File.basename(Dir.pwd) != "base"'))
      assert_equal "not_demonstrated", replay(1)["status"]
    end
  end

  def test_declines_to_attribute_a_load_time_change_to_an_example
    project do
      path = "test/rule_test.rb"
      File.write(path, File.read(path).sub("class RuleTest", "VALUE = allowed(10)\nclass RuleTest").sub("assert allowed(10)", "assert VALUE"))
      assert_equal "changed_file_not_reached", replay(2)["reason"]
    end
  end

  def test_different_test_ids_are_inconclusive
    project do
      path = "test/rule_test.rb"
      File.write(path, File.read(path).sub("  end\nend", "  end\n  def test_extra = assert(true) if allowed(10)\nend"))
      assert_equal "different_tests", replay(2)["reason"]
    end
  end

  def test_no_tracked_changes
    project("n >= 10") { assert_equal "no_changed_ruby_files", replay(2)["reason"] }
  end

  def test_rejects_symlink_test
    project do
      File.symlink("rule_test.rb", "test/link_test.rb")
      err = StringIO.new
      cli = Branchproof::CLI.new(stdout: StringIO.new, stderr: err)
      assert_equal 2, cli.call(%w[regression --test test/link_test.rb --base HEAD])
      assert_includes err.string, "expected one local"
    end
  end
end
