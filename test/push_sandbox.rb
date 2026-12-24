require_relative "git_sandbox"

# A clone on the branch topic, which tracks its base and has one commit, and a folder for review reports.
module PushSandbox
  include GitSandbox
  REVIEWERS = %w[first second].freeze

  def setup
    super
    @reviews = File.join(@dir, "reviews")
    git("switch", "-q", "-c", "topic", "--track", "backup/main") # as Git tracks the base of a new topic branch
    commit_file("a.md", "one\ntwo\n")
  end

  def push(**settings) = ClaudeRuby::Push.new(@folder, base: "backup/main", **settings)

  def reviewed(**) = push(checks: [:reviews], reviewers: REVIEWERS, review_folder: @reviews, **)

  def review(change = push.change, names = [*REVIEWERS, "answers"])
    names.each { |name| ClaudeRuby::Text.write(File.join(@reviews, change, "#{name}.md"), "Nothing found.\n") }
    change
  end

  # A commit of a file with exactly these bytes.
  def commit_bytes(name, bytes)
    File.binwrite(File.join(@folder, name), bytes)
    git("add", "-A")
    git("commit", "-q", "-m", "Change #{name}")
  end

  def remote_id(ref) = git("for-each-ref", "--format=%(objectname)", ref, folder: @remote)

  def assert_refused(*parts, error: ClaudeRuby::Push::Error)
    before = git("for-each-ref", folder: @remote)
    message = assert_raises(error, "must be refused: #{parts.first}") { yield }.message
    parts.each { |part| assert_includes message, part }
    assert_equal before, git("for-each-ref", folder: @remote), "a refused push must send nothing"
    message
  end

  # A submodule in the folder sub of a pushed branch; returns the repository that it comes from.
  def add_submodule
    inner = File.join(@dir, "inner")
    git("init", "-q", "-b", "main", inner, folder: @dir)
    identify(inner)
    commit_file("s.md", "one\n", folder: inner)
    git("-c", "protocol.file.allow=always", "submodule", "--quiet", "add", inner, "sub")
    identify(File.join(@folder, "sub"))
    git("commit", "-q", "-m", "Add a submodule")
    git("push", "-q", "backup", "topic:main")
    inner
  end

  # Another clone moves the submodule on the base to a new commit.
  def move_submodule_elsewhere(inner)
    commit_file("s.md", "two\n", folder: inner)
    other = clone_other
    git("update-index", "--cacheinfo", "160000,#{git('rev-parse', 'HEAD', folder: inner)},sub", folder: other)
    git("commit", "-q", "-m", "Move the submodule", folder: other)
    git("push", "-q", "origin", "main", folder: other)
  end

  # Another clone moves the base, in a file or line of its own.
  def move_base(name, text)
    move_other_clone(name, text)
    git("fetch", "-q", "backup")
  end

  # Another clone moves the base, and this one does not know it.
  def move_other_clone(name = "other.md", text = "x\n")
    other = clone_other
    commit_file(name, text, folder: other)
    git("push", "-q", "origin", "main", folder: other)
  end

  def clone_other
    other = File.join(@dir, "other")
    git("clone", "-q", @remote, other, folder: @dir)
    identify(other)
    other
  end

  def identify(folder)
    git("config", "user.name", "Other", folder:)
    git("config", "user.email", "other@example.com", folder:)
  end
end
