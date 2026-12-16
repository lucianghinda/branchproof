# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require "timeout"

module Branchproof
  # Replay the current test against two copies with different implementation files.
  class Regression
    CODES = { "demonstrated" => 0, "not_demonstrated" => 1, "inconclusive" => 2 }.freeze
    RUNNER = File.expand_path("regression_runner.rb", __dir__)

    def initialize(stdout:)
      @stdout = stdout
    end

    def call(argv)
      args = argv.dup
      json = args.delete("--json")
      @ref = option(args, "--base")
      @test = option(args, "--test")
      raise ArgumentError, "unexpected regression arguments" unless args.empty?

      validate_test
      @workspace = Workspace.new(@ref, @test)
      result = compare
      @stdout.puts(json ? JSON.generate(result) : human(result))
      CODES.fetch(result[:status])
    end

    private

    def option(args, name)
      index = args.index(name)
      value = args.slice!(index, 2).last if index
      raise ArgumentError, "regression requires #{name} VALUE" if !value || value.empty? || value.start_with?("-")

      value
    end

    def validate_test
      valid = @test.match?(%r{\A(?:test/.*_test|spec/.*_spec)\.rb\z})
      return if valid && Workspace.regular?(@test)

      raise ArgumentError, "expected one local test/*_test.rb or spec/*_spec.rb"
    end

    def compare
      result = { schema: "branchproof.regression.v1", base_commit: @workspace.commit, test: @test,
                 files: @workspace.paths, failures: [], status: "inconclusive" }
      return result.merge(reason: "no_changed_ruby_files") if @workspace.paths.empty?

      @workspace.prepare do |dir|
        result[:current] = run(dir, :current)
        return result.merge(reason: "current_did_not_pass") unless result[:current][:status] == "passed"

        @workspace.switch_to_base(dir)
        result[:base] = run(dir, :base)
        verdict(result)
      end
    end

    def verdict(result)
      before = result[:base][:tests]
      after = result[:current][:tests]
      return result.merge(reason: "base_run_incomplete") if result[:base][:status] == "incomplete"
      return result.merge(reason: "different_tests") unless before.keys.sort == after.keys.sort

      compare_failures(result, before, after)
    end

    def compare_failures(result, before, after)
      failures = before.keys.select { |id| before[id][:status] == "assertion" }.sort
      return result.merge(status: "not_demonstrated", reason: "both_passed") if failures.empty?
      return result.merge(reason: "changed_file_not_reached") unless common_hits?(failures, before, after)

      result.merge(status: "demonstrated", failures: failures)
    end

    def common_hits?(failures, before, after)
      failures.all? { |id| before[id][:reached].keys.intersect?(after[id][:reached].keys) }
    end

    def run(dir, side)
      output = File.join(File.dirname(dir), "#{side}.json")
      code = execute(dir, output)
      return { status: "incomplete", tests: {}, exit_code: code } unless File.file?(output)

      rows = JSON.parse(File.read(output), symbolize_names: true)
      tests = rows.to_h { |row| [row.delete(:id), row] }
      status = classify(rows, code) if tests.size == rows.size
      { status: status || "incomplete", tests: tests, exit_code: code }
    end

    def classify(rows, code)
      statuses = rows.map { |row| row[:status] }.uniq
      return "passed" if statuses == ["passed"] && 0.eql?(code)
      return "assertion" if code == 1 && statuses.include?("assertion") && (statuses - %w[passed assertion]).empty?

      "incomplete"
    end

    def execute(dir, output)
      env = { "RAILS_ENV" => "test", "RACK_ENV" => "test", "PWD" => dir, "BUNDLE_GEMFILE" => nil }
      gemfile = File.join(dir, "Gemfile")
      env["BUNDLE_GEMFILE"] = gemfile if File.file?(gemfile)
      command = [RbConfig.ruby, "-Ilib", "-Itest", "-Ispec", RUNNER, @test, output, *@workspace.paths]
      pid = Process.spawn(env, *command, chdir: dir, pgroup: true, in: File::NULL, out: File::NULL, err: File::NULL)
      Timeout.timeout(60) { Process.wait2(pid).last.exitstatus }
    rescue Timeout::Error
      Process.kill("KILL", -pid)
      Process.wait(pid)
      nil
    end

    def human(result)
      lines = ["#{result[:status]}  #{@test} against #{result[:base_commit]}"]
      lines << result[:reason] if result[:reason]
      result[:failures].each { |id| lines << "#{id}  #{result[:base][:tests][id][:exception]} -> passed" }
      lines
    end

    # Keep tests, configuration and dependencies identical on both sides.
    class Workspace
      attr_reader :commit, :paths

      def initialize(ref, test)
        @test = test
        changes = GitChanges.new(root: Dir.pwd, ref: ref).call
        @commit = changes[:base_commit]
        @paths = git("diff", "--no-ext-diff", "--no-renames", "--name-only", "--relative", "-z",
                     @commit, "--", "lib", "app").split("\0").grep(/\.rb\z/).sort
      end

      def self.regular?(path)
        !path.split("/").intersect?(%w[. ..]) && File.file?(path) && File.realpath(path) == File.expand_path(path)
      end

      def prepare
        Dir.mktmpdir("branchproof-regression") do |dir|
          current = File.join(dir, "project")
          @base = File.join(dir, "base")
          copy_files(current)
          FileUtils.cp_r(current, @base)
          restore(@base)
          yield current
        end
      end

      def switch_to_base(dir)
        File.rename(dir, "#{dir}-finished")
        File.rename(@base, dir)
      end

      private

      def git(*)
        data, status = Open3.capture2("git", *, err: File::NULL)
        raise ArgumentError, "cannot read regression source from Git" unless status.success?

        data
      end

      def copy_files(dir)
        (git("ls-files", "-z").split("\0") | [@test]).each do |path|
          next unless File.exist?(path) || File.symlink?(path)
          raise ArgumentError, "cannot replay non-regular file #{path.inspect}" unless Workspace.regular?(path)

          dest = File.join(dir, path)
          FileUtils.mkdir_p(File.dirname(dest))
          FileUtils.copy_file(path, dest)
        end
      end

      def restore(base)
        paths.each { |path| FileUtils.rm_f(File.join(base, path)) }
        git("ls-tree", "-rz", @commit, "--", "lib", "app").split("\0").each do |entry|
          info, path = entry.split("\t", 2)
          next unless paths.include?(path)
          raise ArgumentError, "cannot replay non-regular base source" unless info.start_with?("100")

          write_blob(File.join(base, path), info.split.last)
        end
      end

      def write_blob(dest, oid)
        FileUtils.mkdir_p(File.dirname(dest))
        File.binwrite(dest, git("cat-file", "blob", oid))
      end
    end
  end
end
