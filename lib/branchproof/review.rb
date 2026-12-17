# frozen_string_literal: true

require "json"
require "prism"
require_relative "git_changes"

module Branchproof
  # Compares Ruby decision syntax without loading the target application.
  class Review
    def initialize(stdout:)
      @stdout = stdout
    end

    def call(argv)
      base, paths, json = options(argv)
      changes = GitChanges.new(root: Dir.pwd, ref: base).call(include_patch_lines: true)
      files = changes[:files].select { |file| selected?(file, paths) }
      report = build_report(changes, files)
      @stdout.puts(json ? JSON.generate(report) : render(report))
      report[:status] == "complete" ? 0 : 2
    end

    private

    def build_report(changes, files)
      findings = files.flat_map { |file| compare(file) }
      incomplete = findings.any? { |row| row[:kind] == "ambiguous" }
      { schema: "branchproof.review.v1", complete: !incomplete,
        base: changes[:requested_ref], base_commit: changes[:base_commit],
        status: incomplete ? "incomplete" : "complete",
        files: files.map { |file| file[:path] }, findings: findings }
    end

    def options(argv)
      args = argv.dup
      json = args.delete("--json")
      index = args.index("--base")
      base = index ? args.slice!(index, 2)[1] : "HEAD"
      unknown = args.find { |arg| arg.start_with?("-") }
      raise ArgumentError, "unknown review option #{unknown}" if unknown

      [base, args.map { |path| relative_path(path) }, json]
    end

    def relative_path(path)
      relative = Pathname.new(File.expand_path(path)).relative_path_from(Pathname.pwd).to_s
      raise ArgumentError, "expected a path within the project" if path.empty? || relative.split("/").first == ".."

      relative
    end

    def selected?(file, paths)
      return false unless file[:path].end_with?(".rb")
      return true if paths.empty? || paths.include?(".")

      [file[:path], file[:old_path]].compact.any? do |name|
        paths.any? { |path| name == path || name.start_with?("#{path}/") }
      end
    end

    def compare(file)
      path = file[:path]
      bytes = file[:status] == "D" ? "" : current_bytes(path)
      old = Inventory.new(file.fetch(:old_bytes, ""), path).groups
      current = Inventory.new(bytes, path).groups
      compare_groups(path, old, current)
    end

    def compare_groups(path, old, current)
      (old.keys | current.keys).flat_map do |key|
        Comparison.new(path, key.first).findings(old.fetch(key, []), current.fetch(key, []))
      end
    end

    def current_bytes(path)
      raise ArgumentError, "expected a regular Ruby file: #{path}" unless File.file?(path) &&
                                                                          File.realpath(path) == File.expand_path(path)

      File.binread(path)
    rescue SystemCallError => e
      raise ArgumentError, e.message
    end

    def render(report)
      lines = ["Static review against #{report[:base]} (tracked Ruby files only, no tests run)"]
      lines << "No decision changes found." if report[:findings].empty?
      report[:findings].each { |row| lines.concat(render_finding(row)) }
      lines.join("\n")
    end

    def render_finding(row)
      lines = ["#{row[:path]}:#{row[:line] || row[:old_line]} #{row[:method]} #{row[:kind]}"]
      lines << "  - #{row[:old_context]} #{row[:before]}" if row[:before]
      lines << "  + #{row[:context]} #{row[:after]}" if row[:after]
      lines << "  #{row[:risk]}"
    end

    # Keep one record per outer expression, including a simple method result
    # that might acquire its first short-circuit operand in the other revision.
    class Inventory
      attr_reader :groups

      def initialize(bytes, path)
        parsed = Prism.parse(bytes)
        raise ArgumentError, "cannot review #{path}: #{parsed.errors.first.message}" unless parsed.success?

        @groups = {}
        visit(parsed.value, "<top level>")
      end

      private

      def visit(node, owner)
        case node
        when Prism::ClassNode, Prism::ModuleNode then visit_namespace(node, owner)
        when Prism::DefNode then visit_method(node, owner)
        when Prism::IfNode, Prism::UnlessNode, Prism::WhileNode, Prism::UntilNode
          record(node.predicate, owner, :control, node.type.to_s.delete_suffix("_node"))
          node.each_child_node { |child| visit(child, owner) unless child.equal?(node.predicate) }
        else
          visit_expression(node, owner)
        end
      end

      def visit_namespace(node, owner)
        name = node.constant_path.slice
        visit(node.body, owner == "<top level>" ? name : "#{owner}::#{name}") if node.body
      end

      def visit_method(node, owner)
        body = node.body
        return unless body

        name = method_name(node, owner)
        result = body.body.last if body.is_a?(Prism::StatementsNode)
        if result && Expression.simple?(result)
          body.body[0...-1].each { |child| visit(child, name) }
          record(result, name, :expression, "atom")
        else
          visit(body, name)
        end
      end

      def method_name(node, owner)
        return "#{owner}.#{node.name}" if node.receiver.is_a?(Prism::SelfNode) && owner != "<top level>"
        return "#{node.receiver.slice}.#{node.name}" if node.receiver

        owner == "<top level>" ? node.name.to_s : "#{owner}##{node.name}"
      end

      def visit_expression(node, owner)
        if Expression.decision?(node)
          record(node, owner, :expression, "expression")
        elsif node.is_a?(Prism::LocalVariableWriteNode)
          visit_value(node.value, owner, [:assignment, node.name])
        elsif node.is_a?(Prism::ReturnNode) && (values = node.arguments&.arguments)&.one?
          visit_value(values.first, owner, :return)
        else
          node.each_child_node { |child| visit(child, owner) }
        end
      end

      def visit_value(value, owner, group)
        if Expression.decision?(value) || Expression.simple?(value)
          record(value, owner, group, Expression.decision?(value) ? "expression" : "atom")
        else
          visit(value, owner)
        end
      end

      def record(node, owner, group, context)
        (@groups[[owner, group]] ||= []) << Expression.new(node, context)
      end
    end

    # Prism's structural comparison ignores locations, comments and spacing.
    class Expression
      attr_reader :node, :context

      def self.logical?(node)
        node.is_a?(Prism::AndNode) || node.is_a?(Prism::OrNode)
      end

      def self.comparison?(node)
        node.is_a?(Prism::CallNode) && %i[< <= > >= == != ===].include?(node.name) && node.arguments&.arguments&.one?
      end

      def self.decision?(node)
        logical?(node) || comparison?(node)
      end

      def self.simple?(node)
        node.type.to_s.end_with?("_read_node") ||
          (node.is_a?(Prism::CallNode) && !comparison?(node) && !node.block && !node.arguments)
      end

      def initialize(node, context)
        @node = node
        @context = context
      end

      def same?(other)
        context == other.context && node === other.node # rubocop:disable Style/CaseEquality
      end

      def text
        node.slice.encode("UTF-8")
      end

      def line
        node.location.start_line
      end

      def operands
        return [self.class.new(node, "atom")] unless self.class.logical?(node)

        children.flat_map(&:operands)
      end

      def children
        [node.left, node.right].map do |child|
          child = child.body.body.first while child.is_a?(Prism::ParenthesesNode) && child.body&.body&.one?
          self.class.new(child, "atom")
        end
      end

      def operator
        return node.operator_loc.slice if self.class.logical?(node)

        node.name.to_s if self.class.comparison?(node)
      end
    end

    # Pair only a unique remaining expression after matching unchanged syntax.
    class Comparison
      SHORT_CIRCUIT = "Check short-circuit order, skipped side effects and which value is returned."
      BOUNDARY = "Test equality at the boundary and values on either side."

      def initialize(path, owner)
        @path = path
        @owner = owner
      end

      def findings(old, current)
        previous, remaining = difference(old, current)
        return unpaired(previous, remaining) if previous.empty? || remaining.empty?
        return [] if (previous + remaining).all? { |item| item.context == "atom" }

        [pair(previous, remaining)]
      end

      private

      def difference(old, current)
        remaining = current.dup
        previous = old.reject do |item|
          index = remaining.index { |other| item.same?(other) }
          remaining.delete_at(index) if index
        end
        [previous, remaining]
      end

      def unpaired(previous, remaining)
        (previous + remaining).reject { |item| item.context == "atom" }.map do |item|
          if previous.empty?
            location(nil, item).merge(kind: "decision_added", risk: "Exercise the new decision and its alternatives.")
          else
            location(item, nil).merge(kind: "decision_removed", risk: "Check behavior previously guarded here.")
          end
        end
      end

      def pair(previous, remaining)
        unless previous.one? && remaining.one?
          return { path: @path, method: @owner, kind: "ambiguous", line: remaining.first.line,
                   old_line: previous.first.line, risk: "Multiple decisions changed. Compare the method manually." }
        end

        left = previous.first
        right = remaining.first
        location(left, right).merge(classify(left, right))
      end

      def location(left, right)
        { path: @path, method: @owner, old_line: left&.line, line: right&.line,
          before: left&.text, after: right&.text, old_context: left&.context, context: right&.context }
      end

      def classify(left, right)
        if Expression.logical?(left.node) || Expression.logical?(right.node)
          logical_change(left, right)
        elsif Expression.comparison?(left.node) && Expression.comparison?(right.node)
          comparison_change(left, right)
        else
          { kind: "predicate_changed", risk: "Check both predicate outcomes and which branch runs." }
        end
      end

      def comparison_change(left, right)
        operators = [left.operator, right.operator]
        boundary = [%w[< <=], %w[> >=]].include?(operators.sort)
        if operators.uniq.one?
          unless threshold?(left, right)
            return { kind: "predicate_changed", risk: "Check the changed comparison inputs." }
          end

          boundary = true
        end
        { kind: boundary ? "boundary_changed" : "operator_changed", risk: BOUNDARY,
          old_operator: left.operator, operator: right.operator }
      end

      def threshold?(left, right)
        values = [left, right].map { |item| item.node.arguments.arguments.first }
        values.all? { |value| value.is_a?(Prism::IntegerNode) || value.is_a?(Prism::FloatNode) } &&
          left.node.receiver === right.node.receiver # rubocop:disable Style/CaseEquality
      end

      def nested_change(left, right)
        return unless left.operator == right.operator

        changed = left.children.zip(right.children).reject { |a, b| a.same?(b) }
        return unless changed.one? && changed.first.all? { |item| Expression.decision?(item.node) }

        classify(*changed.first)
      end

      def logical_change(left, right)
        nested = nested_change(left, right)
        return nested if nested

        removed, added = difference(left.operands, right.operands)
        kind = logical_kind(left, right, added, removed)
        { kind: kind, risk: SHORT_CIRCUIT, old_operator: left.operator, operator: right.operator,
          added: added.map(&:text), removed: removed.map(&:text) }
      end

      def logical_kind(left, right, added, removed)
        return "operand_added" if removed.empty? && added.any?
        return "operand_removed" if added.empty? && removed.any?
        return "operator_changed" if (added + removed).empty? && left.operator != right.operator

        "predicate_changed"
      end
    end
  end
end
