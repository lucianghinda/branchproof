# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "stringio"
require "json"
require "fileutils"

class TestAgentWorkflow < Minitest::Test
  def project
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        FileUtils.mkdir_p(%w[lib test])
        File.write("lib/access.rb", "def allowed(paid, blocked); if paid && !blocked; true; else; false; end; end\n")
        File.write("test/access_test.rb", <<~RUBY)
          require "minitest/autorun"
          require_relative "../lib/access"
          class AccessTest < Minitest::Test
            def test_active = assert(allowed(true, false))
            def test_unpaid = refute(allowed(false, false))
          end
        RUBY
        yield
      end
    end
  end

  def cli(*args, expected: 0)
    out = StringIO.new
    err = StringIO.new
    code = Branchproof::CLI.new(stdout: out, stderr: err).call(args)
    assert_equal expected, code, err.string + out.string[0, 400]
    out.string
  end

  def test_init_is_safe_and_detects_ambiguous_projects
    project do
      FileUtils.mkdir_p("spec")
      File.write("spec/access_spec.rb", "")
      cli("init", expected: 2)
      config = JSON.parse(cli("init", "--framework", "minitest", "--dry-run"))
      refute_path_exists ".branchproof.json"
      assert_equal "minitest", config["framework"]
      cli("init", "--framework", "minitest")
      cli("init", "--framework", "rspec", expected: 2)
      assert_equal config, JSON.parse(File.read(".branchproof.json"))
    end
  end

  def test_saved_workflow
    project do
      cli("init")
      first = JSON.parse(cli("check", "--json", "--save", "before.json"))
      assert first["complete"]
      assert_equal 1, first["total_gaps"]
      gap = first.fetch("gaps").first
      assert_equal "lib/access.rb", gap["file"]
      assert_includes gap["reaching_tests"].join, "test_active"
      assert_includes gap["missing_cases"].map { |rule| rule["conditions"] }, %w[true true]
      assert_operator JSON.generate(first).bytesize, :<, File.size("before.json")
      cli("check", "--save", "before.json", expected: 2)
      File.open("test/access_test.rb", "a") { |f| f.puts "class AccessTest; def test_blocked = refute(allowed(true, true)); end" }
      cli("check", "--save", "after.json")
      FileUtils.rm_rf("test")
      assert_equal first, JSON.parse(cli("gaps", "before.json", "--json"))
      assert_includes cli("explain", gap["id"][0, 12], "before.json"), "blocked"
      cli("explain", "missing", "before.json", expected: 2)
      result = JSON.parse(cli("verify", "before.json", "after.json", "--json"))
      assert_equal [gap["id"]], result["closed"]
      assert_equal "verified", result["status"]
      cli("verify", "before.json", "before.json", expected: 1)
      cli("verify", "after.json", "before.json", expected: 2)
    end
  end

  def test_failed_tests_do_not_yield_closure
    project do
      cli("check", "--save", "before.json")
      File.open("test/access_test.rb", "a") { |f| f.puts "class AccessTest; def test_failure = flunk; end" }
      result = JSON.parse(cli("check", "--json", "--save", "failed.json", expected: 1))
      refute result.fetch("complete")
      assert_equal "FAILED", result.dig("baseline", "status")
      cli("verify", "before.json", "failed.json", expected: 2)
    end
  end

  def test_check_honors_the_explicit_selection_from_doctor
    project do
      File.write(".branchproof.json", "{}")
      data = JSON.parse(cli("check", "lib/**/*.rb", "--test", "test/**/*_test.rb", "--no-config",
                            "--framework", "minitest", "--json"))
      assert data["complete"]
      assert_equal 2, data.dig("baseline", "executed_tests")
    end
  end

  def test_verification_rejects_source_drift_and_invalid_reports
    project do
      cli("check", "--save", "before.json")
      File.open("lib/access.rb", "a") { |f| f.puts "# changed" }
      cli("check", "--save", "after.json")
      cli("verify", "before.json", "after.json", expected: 2)
      File.write("bad.json", "{}")
      cli("gaps", "bad.json", expected: 2)
      cli("gaps", "before.json", "--top", "0", expected: 2)
    end
  end
end
