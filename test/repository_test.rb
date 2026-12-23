require "minitest/autorun"
require_relative "git_sandbox"

class RepositoryTest < Minitest::Test
  include GitSandbox

  def repository(folder = @folder) = ClaudeRuby::Repository.new(folder)

  def assert_refused(text, folder = @folder)
    error = assert_raises(ClaudeRuby::Repository::Error, "the folder must be refused: #{text}") { repository(folder) }
    assert_includes error.message, text
  end

  def test_refuses_a_folder_that_does_not_exist
    assert_refused "is not a folder", File.join(@dir, "none")
  end

  def test_refuses_a_folder_without_a_repository
    plain = File.join(@dir, "plain")
    Dir.mkdir(plain)
    assert_refused "run git init", plain
  end

  def test_refuses_a_folder_inside_a_repository
    write("sub/b.md", "x\n")
    assert_refused "name its top folder", File.join(@folder, "sub")
  end

  def test_refuses_a_bare_repository
    assert_refused "no work tree", @remote
  end

  def test_refuses_an_unfinished_merge
    git("checkout", "-q", "-b", "other")
    commit_file("a.md", "other\n")
    git("checkout", "-q", "main")
    commit_file("a.md", "main\n")
    assert_raises(ClaudeRuby::Command::Failure) { git("merge", "other") }
    assert_refused "a merge is not finished"
  end

  def test_refuses_a_detached_head
    git("checkout", "-q", "--detach")
    assert_refused "run git switch"
  end

  def test_refuses_a_branch_without_an_upstream
    git("checkout", "-q", "-b", "topic")
    assert_refused "git push -u REMOTE topic"
  end

  def test_refuses_a_missing_identity
    %w[GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL EMAIL].each { |name| ENV.delete(name) }
    git("config", "--remove-section", "user")
    git("config", "user.useConfigOnly", "true")
    assert_refused "set user.name and user.email"
  end

  def test_a_program_that_is_not_installed_is_named
    error = assert_raises(ClaudeRuby::Command::Error) { ClaudeRuby::Command.capture("claude-rb-no-such-program") }
    assert_includes error.message, "claude-rb-no-such-program was not found; install it"
    error = assert_raises(ClaudeRuby::Gh::Error) { ClaudeRuby::Gh.new(["claude-rb-no-such-program"]).run("x") }
    assert_includes error.message, "install the GitHub CLI"
  end

  def test_stage_names_new_changed_and_deleted_files
    write("été notes/b.md", "x\n")
    write("c.md", "x\n")
    File.delete(File.join(@folder, "a.md"))
    assert_equal ["a.md", "c.md", "été notes/b.md"], repository.stage
  end

  def test_outgoing_lines_have_their_places
    write("a.md", "zero\none\n++ header\n@@ -1 +9 @@\n")
    write("b c.md", "x\ny")
    subject = repository
    subject.stage
    assert_equal [["a.md:1", "zero"], ["a.md:3", "++ header"], ["a.md:4", "@@ -1 +9 @@"], ["b c.md:1", "x"], ["b c.md:2", "y"]],
                 subject.outgoing_lines
  end

  def test_outgoing_lines_hold_a_waiting_commit_also_after_its_text_was_removed
    commit_file("b.md", "first\n")
    commit_file("b.md", "second\n")
    assert_equal %w[first second], repository.outgoing_lines.map(&:last).sort
  end

  def test_outgoing_lines_read_a_file_in_another_encoding
    File.binwrite(File.join(@folder, "latin.txt"), "caf\xE9\n".b)
    subject = repository
    subject.stage
    assert_equal [["latin.txt:1", "caf\xE9".b]], subject.outgoing_lines
  end
end
