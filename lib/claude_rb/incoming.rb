module ClaudeRuby
  # Which changes of others a merge may bring: plain files below the named folders, and none whose path has a refused name or
  # one that a system can read as another.
  # The folders are compared exactly, and the refused names without letter case and in one form of their
  # accents, because some disks find a file under each of them.
  class Incoming
    # The modes that a change may leave: a deleted file, a file, a program. A link or a submodule can lead out of a folder.
    PLAIN = %w[000000 100644 100755].freeze #: Array[String]
    # A name that every system reads as it is written. Windows takes RULES~1.MD for the short form of a longer name, drops a dot
    # or a blank at the end, and splits at "\" and ":"; other disks skip characters that are not seen; "." and ".." lead elsewhere.
    NAME = %r{(?:(?!~\d)[^/\\:\p{Cc}\p{Cf}])*[^/\\:\p{Cc}\p{Cf}. ]} #: Regexp
    PATH = %r{\A#{NAME}(?:/#{NAME})*\z} #: Regexp
    REFUSED = /\A!#{NAME}\z/ #: Regexp

    # An entry is a folder by its path in the repository, such as notes/inbox, or "!" and the name of a file or folder that
    # is refused at every depth, such as !settings.json. Raises ArgumentError for another form, and without a folder.
    #: (Array[String] entries) -> void
    def initialize(entries)
      refused, @folders = entries.partition { |entry| entry.start_with?("!") } #: [Array[String], Array[String]]
      wrong = refused.grep_v(REFUSED) + @folders.grep_v(PATH)
      raise ArgumentError, "Write a folder of incoming changes as notes/inbox, and a refused name as !NAME, not #{wrong.first.inspect}." if wrong.any?
      raise ArgumentError, "Name a folder of incoming changes beside #{refused.join(', ')}." if @folders.empty?

      @below = @folders.map { |folder| "#{folder}/" } #: Array[String]
      @refused = refused.to_set { |entry| key(entry.delete_prefix("!")) } #: Set[String]
    end

    # Whether a change that leaves this mode at this path may come in. O(n) time in the length of the path, for a few folders.
    #: (String mode, String path) -> bool
    def allow?(mode, path)
      PLAIN.include?(mode) && path.valid_encoding? && path.start_with?(*@below) && PATH.match?(path) && path.split("/").none? { |name| @refused.include?(key(name)) }
    end

    #: () -> String
    def to_s = "plain files below #{@folders.join(', ')}#{" without the names #{@refused.join(', ')}" if @refused.any?}"

    private

    # What a name is compared by.
    #: (String name) -> String
    def key(name) = name.unicode_normalize.downcase(:fold).unicode_normalize
  end
end
