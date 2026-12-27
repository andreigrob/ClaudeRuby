module ClaudeRuby
  class Backup
    # One worktree of a repository, as Git lists it.
    class Worktree
      NO_COMMIT = /\A0+\z/ #: Regexp
      # What a part of a branch name cannot hold in Git, and blanks and signs that a shell reads.
      UNUSABLE = /[^\p{Word}.-]+|\A\.|\.{2,}|\.lock\z|\.\z/ #: Regexp

      attr_reader :folder #: String
      attr_reader :head #: String?
      attr_reader :detached #: bool

      #: (String folder, String? head, detached: bool) -> void
      def initialize(folder, head, detached:)
        @folder = folder
        @head = head unless head.to_s.match?(NO_COMMIT)
        @detached = detached
      end

      # The name of its folder, as a part of a branch name.
      #: () -> String
      def name = File.basename(@folder).gsub(UNUSABLE, "-")
    end
  end
end
