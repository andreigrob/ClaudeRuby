require_relative "text"

module ClaudeRuby
  # The review reports of changes, kept as files: FOLDER/CHANGE/REVIEWER.md, and the answers of the author to
  # their findings in FOLDER/CHANGE/answers.md.
  class Reviews
    # Raised for a report that cannot be kept; the message says why.
    class Error < StandardError; end

    ANSWERS = "answers" #: String
    NAME = /\A[A-Za-z0-9][\w.-]*\z/ #: Regexp
    DEVICE = /\A(?:con|prn|aux|nul|com\d|lpt\d)(?:\.|\z)/i #: Regexp
    CHANGE = /\A\h{64}\z/ #: Regexp

    # What a change still needs, as `missing` says it, in the folder that holds most of its reports: `folder` can be a
    # pattern of Dir.glob, such as `items/*/reviews`. An existing folder is taken by its name.
    # A relative folder starts in `base`. O(f * n) time for f folders and n reviewers.
    #: (String folder, String change, Array[String] reviewers, ?base: String) -> Array[String]
    def self.missing(folder, change, reviewers, base: Dir.pwd)
      path = File.expand_path(Path.from(folder), base)
      folders = File.directory?(path) ? [path] : Dir.glob(Path.from(folder), base:).map { |name| File.expand_path(name, base) }
      folders.map { |name| new(name).missing(change, reviewers) }.min_by(&:size) || new(path).needs(change, reviewers).values
    end

    #: (String folder) -> void
    def initialize(folder)
      @folder = Path.from(folder)
    end

    # Raises Error for names that cannot each have a report of their own. Letter case does not tell two files apart on
    # every computer, and Windows keeps the names of devices. O(n) time in the number of names.
    #: (Array[String] names) -> void
    def check_reviewers(names)
      unusable = names.find { |name| name.casecmp?(ANSWERS) || name.match?(DEVICE) || !name.match?(NAME) }
      raise Error, "#{unusable.inspect} cannot name a reviewer; use letters, digits, dots, - and _, but not #{ANSWERS} or a device of Windows such as nul." if unusable

      repeated = names.map(&:downcase).tally.find { |_, count| count > 1 }
      raise Error, "The reviewer #{repeated.first} is named more than once." if repeated
    end

    # Keeps the report of a reviewer, in place of an earlier one for the same change, and returns its path. Answers that
    # are older than a new text are kept under another name, because they do not answer it.
    #: (String change, String reviewer, String text) -> String
    def save(change, reviewer, text)
      raise Error, "#{change.inspect} is not a change ID; print it with claude_rb change FOLDER." unless change.match?(CHANGE)
      check_reviewers([reviewer])
      raise Error, "The report of #{reviewer} for the change #{change} is empty." if text.strip.empty?

      file = path(change, reviewer)
      set_aside(path(change, ANSWERS)) unless Path.bytes(file) == Lf.lf(text).b
      Text.write(file, text)
      file
    end

    # What a change still needs, in words: a report of each reviewer, and the answers.
    # O(n) time in the number of reviewers.
    #: (String change, Array[String] reviewers) -> Array[String]
    def missing(change, reviewers) = needs(change, reviewers).select { |file, _| Path.bytes(file).to_s.strip.empty? }.values

    # Each file that a change needs, with the words that say so while it is missing.
    #: (String change, Array[String] reviewers) -> Hash[String, String]
    def needs(change, reviewers)
      reviewers.to_h { |reviewer| [reviewer, "review by #{reviewer}"] }.merge(ANSWERS => "answers to its reviews").to_h do |name, need|
        file = path(change, name)
        [file, "the change has no #{need} (#{file})"]
      end
    end

    private

    # Two reviewers can save at the same time; the second one then finds no answers.
    #: (String answers) -> void
    def set_aside(answers)
      FileLock.hold([answers]) do
        File.rename(answers, answers.sub(/\.md\z/, "-#{Time.now.strftime('%Y%m%d-%H%M%S-%L')}.old")) if File.file?(answers)
      end
    end

    # In lower case, so that a report is found on every computer when the letter case differs.
    #: (String change, String name) -> String
    def path(change, name) = File.join(@folder, change.downcase, "#{name.downcase}.md")
  end
end
