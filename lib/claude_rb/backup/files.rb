require "fileutils"
require "tmpdir"
require_relative "../repository"

module ClaudeRuby
  class Backup
    # The files of a worktree, read through an index of its own in any state of the worktree: also without a branch, or in
    # an unfinished merge.
    class Files < Repository
      # The tree of all files as they are now, also untracked ones, without ignored ones and without the folders of
      # `except`. The copy of the index keeps what Git knows of unchanged files, so it reads only the others; the index
      # itself stays as it is. A split index would leave a file in the Git folder.
      #: (except: Array[String]) -> String
      def tree(except:)
        Dir.mktmpdir do |folder|
          copy = File.join(folder, "index")
          index = File.expand_path(git("rev-parse", "--git-path", "index").strip, @folder)
          FileUtils.cp(index, copy, preserve: true) if File.file?(index)
          env = { "GIT_INDEX_FILE" => copy }
          git("-c", "core.splitIndex=false", "add", "--sparse", "-A", "--", ".", *except.map { |path| ":(exclude,literal)#{path}" }, env:)
          git("-c", "core.splitIndex=false", "write-tree", env:).strip
        end
      end

      private

      #: () -> bool
      def needs_branch? = false

      #: () -> void
      def check_commit = nil
    end
  end
end
