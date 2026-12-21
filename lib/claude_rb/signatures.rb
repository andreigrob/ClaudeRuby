require_relative "text"

module ClaudeRuby
  # Reads the public method signatures (`#:` comments) of a lib/ folder and writes them as Markdown,
  # so the API reference in the READMEs is generated from the code.
  module Signatures
    # One public method: owner below ClaudeRuby (`Draft::Post`), name with `.` or `#`, RBS type, summary sentence.
    # @rbs skip
    Entry = Data.define(:owner, :name, :type, :summary)

    BEGIN_MARK = "<!-- signatures:begin -->" #: String
    END_MARK = "<!-- signatures:end -->" #: String
    REGION = /(?<=#{Regexp.escape(BEGIN_MARK)}\n).*?(?=#{Regexp.escape(END_MARK)})/m #: Regexp
    ROOT_MODULE = "ClaudeRuby" #: String
    OPEN = /^( *)(?:module|class) ([A-Z]\w*)(?:\s*<\s*\S+)?\s*$/ #: Regexp
    DEF = /^ *def (self\.)?([a-z]\w*[!?]?)/ #: Regexp
    SIGNATURE = /^ *#: (.*)$/ #: Regexp
    COMMENT = /^ *# ?(.*)$/ #: Regexp
    PRIVATE = /^ *private\s*$/ #: Regexp
    PRIVATE_CLASS_METHOD = /^ *private_class_method (.*)$/ #: Regexp

    # The public methods of every file under root/lib, sorted by owner, then in source order.
    # O(n log n) in the number of lines (one pass per file, then a stable sort by owner).
    #: (String root) -> Array[Entry]
    def self.scan(root)
      Dir[File.join(root, "lib", "**", "*.rb")].sort.flat_map { |path| file_entries(Text.read(path).lines) }
                                                 .each_with_index.sort_by { |entry, index| [entry.owner, index] }.map(&:first)
    end

    # Markdown with one heading, an rbs block and a summary list per owner. O(n) in the number of entries.
    #: (Array[Entry] entries) -> String
    def self.markdown(entries)
      entries.group_by(&:owner).map do |owner, methods|
        signatures = methods.map { |entry| "#{owner}#{entry.name}: #{entry.type}\n" }.join
        summaries = methods.reject { |entry| entry.summary.empty? }.map { |entry| "- `#{owner}#{entry.name}`: #{entry.summary}\n" }.join
        "### #{owner}\n\n```rbs\n#{signatures}```\n#{summaries.empty? ? '' : "\n#{summaries}"}"
      end.join("\n")
    end

    # The text with the region between BEGIN_MARK and END_MARK replaced by the generated Markdown.
    #: (String text, String generated) -> String
    def self.fill(text, generated)
      raise ArgumentError, "No #{BEGIN_MARK} ... #{END_MARK} region; add the markers on lines of their own." unless text.match?(REGION)

      text.sub(REGION) { generated }
    end

    # The entries of one file: a stack of open modules and classes (with their indentation and private state),
    # and the private_class_method names of the file. O(n) in its lines.
    #: (Array[String] lines) -> Array[Entry]
    def self.file_entries(lines)
      hidden = lines.flat_map { |line| line[PRIVATE_CLASS_METHOD, 1].to_s.scan(/:(\w+[!?]?)/).flatten }.to_set
      frames = [] #: Array[[String, String, bool]]
      lines.each_with_index.filter_map do |line, index|
        method = DEF.match(line)
        next entry(lines, index, method, frames, hidden) if method

        track(frames, line)
        nil
      end
    end

    # Opens, closes or marks private the innermost module or class. O(1).
    #: (Array[[String, String, bool]] frames, String line) -> void
    def self.track(frames, line)
      if (open = OPEN.match(line)) then frames << [open[1].to_s, open[2].to_s, false]
      elsif frames.any? && line == "#{frames.last&.first}end\n" then frames.pop
      elsif line.match?(PRIVATE) && frames.any? then frames[-1] = [frames[-1][0], frames[-1][1], true]
      end
    end

    #: (Array[String] lines, Integer index, MatchData method, Array[[String, String, bool]] frames, Set[String] hidden) -> Entry?
    def self.entry(lines, index, method, frames, hidden)
      class_method = !method[1].nil?
      name = method[2].to_s
      type = lines[index - 1].to_s[SIGNATURE, 1]
      return if type.nil? || name == "initialize" || frames.empty?
      return if class_method ? hidden.include?(name) : frames.last&.last

      owner = frames.map { |frame| frame[1] }.drop_while { |part| part == ROOT_MODULE }.join("::")
      Entry.new(owner:, name: "#{class_method ? '.' : '#'}#{name}", type:, summary: summary(lines, index - 2))
    end

    # The first sentence of the comment lines that end at index. O(k) in the comment's lines.
    #: (Array[String] lines, Integer index) -> String
    def self.summary(lines, index)
      first = index
      first -= 1 while first >= 0 && lines[first].to_s.match?(COMMENT) && !lines[first].to_s.match?(SIGNATURE)
      comment = lines[(first + 1)..index].to_a.map { |line| line[COMMENT, 1].to_s }.join(" ")
      comment[/\A.*?\.(?=\s|\z)/] || comment
    end

    private_class_method :file_entries, :track, :entry, :summary
  end
end
