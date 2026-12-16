# frozen_string_literal: true

require "optparse"

module Branchproof
  # One fresh execution for check. The other commands never load application code.
  class Workflow
    COMMANDS = %w[init check gaps explain verify].freeze

    def initialize(stdout)
      @stdout = stdout
      @top = AgentReport::LIMIT
    end

    def call(argv, &)
      command, *args = argv
      return init(args) if command == "init"

      args = options(command, args)
      return check(args, &) if command == "check"
      return verify(args) if command == "verify"

      inspect_snapshot(command, args)
    rescue OptionParser::ParseError => e
      raise ArgumentError, e.message
    end

    private

    def init(args)
      dry_run = args.delete("--dry-run")
      raise ArgumentError, "expected --framework NAME" unless args.empty? || args == ["--framework", args.last]

      config = JSON.pretty_generate(Configuration.detect(root: Dir.pwd, framework: args.last || "auto"))
      if dry_run
        @stdout.puts config
      else
        File.open(".branchproof.json", "wx") { |file| file.puts config }
        @stdout.puts "Created .branchproof.json. Review the selection with branchproof doctor."
      end
      0
    end

    def options(command, args)
      raise ArgumentError, "unexpected built-in option" if args.intersect?(%w[--help --version -h -v])

      parser = OptionParser.new
      parser.on("--json") { @json = true }
      parser.on("--top N", Integer) { |n| @top = n } if %w[check gaps].include?(command)
      check_options(parser) if command == "check"
      parser.require_exact = true
      parser.parse!(args)
      raise ArgumentError, "--top must be positive" unless @top.positive?

      args
    end

    def check_options(parser)
      parser.on("--save FILE") { |path| @save = path }
      @analysis = []
      parser.on("--no-config") { @analysis << "--no-config" }
      %w[test include framework project changed-since config].each do |name|
        parser.on("--#{name} VALUE") { |val| @analysis.push("--#{name}", val) }
      end
    end

    def check(args)
      raise ArgumentError, "snapshot path already exists" if @save && File.exist?(@save)
      raise ArgumentError, "unexpected option" if args.any? { |arg| arg.start_with?("-") }

      data, code = yield(args + @analysis)
      File.open(@save, "wx", 0o600) { |file| file.write(JSON.generate(data)) } if @save
      display(AgentReport.new(data).to_h(top: @top))
      code
    end

    def inspect_snapshot(command, args)
      focus = args.shift if command == "explain" && args.size == 2
      raise ArgumentError, "expected a decision ID and snapshot" if command == "explain" && !focus
      raise ArgumentError, "expected one snapshot" unless args.size == 1

      data = SavedReport.read(args.first)
      display(AgentReport.new(data).to_h(top: @top, focus: focus))
      Report.from_document(document: data).exit_code
    end

    def display(result)
      return @stdout.puts(JSON.generate(result)) if @json

      @stdout.puts "#{result[:baseline]["status"]} | #{result[:scope]["status"]} scope | " \
                   "#{result[:total_gaps]} decisions with gaps | #{result[:unsupported]} unsupported"
      display_status(result)
      result[:gaps].each { |row| show_decision(row) }
    end

    def display_status(result)
      @stdout.puts "Evidence incomplete" unless result[:complete]
      @stdout.puts "Coverage policy: #{result[:policy]}" if result[:policy]
      @stdout.puts "Changed coverage policy: #{result[:changed_policy]}" if result[:changed_policy]
      result[:diagnostics].each { |item| @stdout.puts "#{item[:code]}: #{item[:message]}" }
    end

    def show_decision(row)
      row => { file:, line:, expression:, id:, summary:, ** }
      @stdout.puts "#{file}:#{line}  #{expression}  [#{id}]", "  #{summary}"
      @stdout.puts "  #{OperandSelection.describe(row[:operand_selection])}" if row[:operand_selection]
      row[:missing_cases].each { |rule| show_candidate(row[:conditions], rule) }
      { unproven: "Unproven", missing_alternatives: "Missing", reaching_tests: "Reached by" }.each do |key, label|
        @stdout.puts "  #{label}: #{row[key].join(", ")}" if row[key].any?
      end
    end

    def show_candidate(conditions, rule)
      values = conditions.zip(rule[:conditions]).map { |pair| pair.join("=") }
      @stdout.puts "  Candidate: #{values.join(", ")} => #{rule[:outcome]}"
    end

    def verify(args)
      raise ArgumentError, "expected BEFORE AFTER" unless args.size == 2

      before, after = args.map { |path| AgentReport.new(SavedReport.read(path)) }
      result = Verification.new(before, after).call
      @stdout.puts(@json ? JSON.generate(result) : verdict(result))
      result[:status] == "verified" ? 0 : 1
    end

    def verdict(result)
      "#{result[:status]}: #{result[:closed].size} closed, " \
        "#{result[:remaining].size} remaining, #{result[:regressed].size} regressed"
    end
  end
end
