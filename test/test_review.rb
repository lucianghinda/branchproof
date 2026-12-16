# frozen_string_literal: true

require "test_helper"
require "branchproof/review"
require "tmpdir"
require "stringio"

class TestReview < Minitest::Test
  def setup
    @root = Dir.mktmpdir("branchproof-review-")
    git("init", "-q")
    git("config", "user.name", "Branchproof Test")
    git("config", "user.email", "branchproof@example.test")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_reports_added_and_removed_operands_by_method_without_running_ruby
    baseline("class Policy\n  def ok? = paid?\n  def fail? = bad? || late?\nend\n")
    write("raise 'never run'\nclass Policy\n  def ok? = paid? && active?\n  def fail? = bad?\nend\n")
    added, removed = report.fetch("findings")

    assert_equal "operand_added", added["kind"]
    assert_equal ["active?"], added["added"]
    assert_equal "Policy#ok?", added["method"]
    assert_equal 2, added["old_line"]
    assert_equal 3, added["line"]
    assert_equal "operand_removed", removed["kind"]
    assert_equal ["late?"], removed["removed"]
    assert_match(/short.circuit/i, removed["risk"])
  end

  def test_operator_and_boundary_changes_include_both_expressions
    baseline("def a = x && y\ndef b = age > 18\ndef c = count <= 3\n")
    write("def a = x || y\ndef b = age >= 18\ndef c = count <= 4\n")
    rows = report.fetch("findings")
    assert_equal(%w[operator_changed boundary_changed boundary_changed], rows.map { |row| row["kind"] })
    assert_equal "age > 18", rows[1]["before"]
    assert_equal "age >= 18", rows[1]["after"]
    assert_match(/equality/, rows[1]["risk"])
    assert_match(/policy.rb:2.*b/, review("--base", "HEAD", "policy.rb"))
  end

  def test_ignores_formatting_comments_and_unchanged_guards
    baseline("def allow\n return if a && b\n return if c\nend\n")
    write("def allow\n return if a  &&  b # same\n return if c && d\nend\n")
    rows = report.fetch("findings")
    assert_equal 1, rows.size
    assert_equal ["d"], rows.first["added"]
  end

  def test_ambiguous_pairing_never_claims_an_operator_change
    baseline("return if a && b\nreturn if c && d\n")
    write("return if e || f\nreturn if g || h\n")
    result = report(status: 2)
    assert_equal "incomplete", result["status"]
    assert_equal(["ambiguous"], result["findings"].map { |row| row["kind"] })
  end

  def test_scopes_to_tracked_paths_and_excludes_untracked_files
    baseline("if a\nend\n")
    write("if a || b\nend\n")
    write("invalid(", "untracked.rb")
    write("if other\nend\n", "other.rb")
    git("add", "other.rb")
    assert_equal ["policy.rb"], report("./policy.rb")["files"]
    assert_equal %w[other.rb policy.rb], report["files"]
    assert_equal "decision_added", report["findings"].first["kind"]
    File.delete(File.join(@root, "policy.rb"))
    assert_equal "decision_removed", report("policy.rb")["findings"].first["kind"]
  end

  def test_rejects_bad_options_refs_unparseable_files_and_escaping_paths
    baseline("if a\nend\n")
    assert_empty report["findings"]
    assert_raises(ArgumentError) { review("--no-such-option") }
    assert_raises(ArgumentError) { review("--base") }
    assert_raises(ArgumentError) { review("--base", "HEAD", "--base", "HEAD") }
    assert_raises(ArgumentError) { review("--base", "missing-ref") }
    assert_raises(ArgumentError) { review("../policy.rb") }
    write("if (")
    assert_raises(ArgumentError) { review }
    File.delete(File.join(@root, "policy.rb"))
    File.symlink(File::NULL, File.join(@root, "policy.rb"))
    assert_raises(ArgumentError) { review }
  end

  def test_cli_with_a_non_default_base_and_repeated_operands
    baseline("def self.valid? = a && b\n")
    write("def self.valid? = a && b && b\n")
    git("commit", "-qam", "repeat the check")
    output = StringIO.new
    result = Dir.chdir(@root) do
      Branchproof::CLI.new(stdout: output, stderr: StringIO.new).call(%w[review --base HEAD~1 . --json])
    end
    assert_equal 0, result
    data = JSON.parse(output.string)
    assert_equal "branchproof.review.v1", data["schema"]
    assert data["complete"]
    assert_equal ["b"], data["findings"].first["added"]
    assert_equal "self.valid?", data["findings"].first["method"]
  end

  def test_nested_logical_changes_and_boundary_inside_guard
    baseline("def a = (x && y) || z\ndef b = paid? && age < 18\ndef c = age >= 18\n")
    write("def a = (x || y) || z\ndef b = paid? && age <= 18\ndef c = height >= 18\n")
    rows = report.fetch("findings")
    assert_equal(%w[operator_changed boundary_changed predicate_changed], rows.map { |row| row["kind"] })
    assert_equal "&&", rows.first["old_operator"]
    assert_equal "||", rows.first["operator"]
  end

  def test_explicit_returns_assignments_and_control_inversion
    baseline("def a\n return eligible?\nend\nallowed = valid?\nrun if paid?\n")
    write("def a\n return eligible? && paid?\nend\nallowed = valid? || admin?\nrun unless paid?\n")
    rows = report.fetch("findings")
    assert_equal(%w[operand_added operand_added predicate_changed], rows.map { |row| row["kind"] })
    assert_equal "if", rows.last["old_context"]
    assert_equal "unless", rows.last["context"]
  end

  def test_replacing_a_whole_guard_does_not_invent_an_operator_change
    baseline("run if a && b\n")
    write("run if c\n")
    assert_equal "predicate_changed", report["findings"].first["kind"]
  end

  private

  def git(*)
    system("git", *, chdir: @root, exception: true)
  end

  def write(bytes, path = "policy.rb")
    File.write(File.join(@root, path), bytes)
  end

  def baseline(bytes)
    write(bytes)
    git("add", "policy.rb")
    git("commit", "-qm", "baseline")
  end

  def report(*, status: 0)
    JSON.parse(review(*, "--json", status: status))
  end

  def review(*args, status: 0)
    output = StringIO.new
    result = Dir.chdir(@root) { Branchproof::Review.new(stdout: output).call(args) }
    assert_equal status, result
    output.string
  end
end
