# frozen_string_literal: true

require "json"

module Branchproof
  # Child-only observer. Test output is never parsed as evidence.
  class RegressionRunner
    def initialize(output, paths)
      @output = output
      @paths = paths.to_h { |path| [File.expand_path(path), path] }
      @rows = []
      @trace = TracePoint.new(:call, :line) do |event|
        path = @paths[event.path]
        @hits[path] ||= event.lineno if path
      end
    end

    def start
      @hits = {}
      @trace.enable
    end

    def finish(id, status, failure)
      @trace.disable
      @rows << { id: id, status: status, exception: failure&.class&.name, reached: @hits }
    end

    def save
      File.write(@output, JSON.generate(@rows))
    end

    def example_started(_notification)
      start
    end

    def example_finished(notification)
      example = notification.example
      result = example.execution_result
      failure = result.exception
      status = result.status.to_s
      status = "assertion" if status == "failed" && defined?(RSpec::Expectations::ExpectationNotMetError) &&
                              failure.instance_of?(RSpec::Expectations::ExpectationNotMetError)
      finish(example.id, status, failure)
    end

    def rspec(file)
      require "rspec/core"
      RSpec.configuration.reporter.register_listener(self, :example_started, :example_finished)
      code = RSpec::Core::Runner.run([file, "--seed", "1"])
      save unless RSpec.world.non_example_failure
      exit code
    end

    def minitest(file)
      require "minitest/autorun"
      install_reporter
      Minitest.after_run { save }
      ARGV.push("--seed", "1")
      require File.expand_path(file)
    end

    def install_reporter
      probe = self
      reporter = Class.new(Minitest::AbstractReporter) do
        define_method(:prerecord) { |*| probe.start }
        define_method(:record) { |test| probe.record(test) }
      end
      Minitest.extensions << "branchproof_regression"
      Minitest.define_singleton_method(:plugin_branchproof_regression_init) { |_| self.reporter << reporter.new }
    end

    def record(test)
      status = if test.passed?
                 "passed"
               elsif test.failures.map(&:class).uniq == [Minitest::Assertion]
                 "assertion"
               else
                 "error"
               end
      finish("#{test.class_name}##{test.name}", status, test.failure)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  file, output, *paths = ARGV.shift(ARGV.length)
  runner = Branchproof::RegressionRunner.new(output, paths)
  file.end_with?("_spec.rb") ? runner.rspec(file) : runner.minitest(file)
end
