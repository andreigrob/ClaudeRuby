require "fileutils"
require "tmpdir"
require "claude_rb"

# A clone with one pushed commit, and its bare remote, in a temporary folder. Git reads no configuration of the
# machine. The first use builds a template that each test copies, because a copy is faster than eight git calls.
module GitSandbox
  SECRET = "ghp_#{'a1' * 18}".freeze
  PASSWORD = "pass-word".freeze

  # Stands in for gh: answers the visibility and counts the questions.
  class FakeGh
    attr_reader :calls, :questions

    def initialize(visibility)
      @visibility = visibility
      @calls = 0
      @questions = []
    end

    def json(*arguments)
      @calls += 1
      @questions << arguments
      { "visibility" => @visibility }
    end
  end

  def self.template
    @template ||= Dir.mktmpdir.tap do |dir|
      Minitest.after_run { FileUtils.remove_entry(dir) }
      run = ->(folder, *arguments) { ClaudeRuby::Command.capture("git", *arguments, chdir: folder) }
      folder = File.join(dir, "folder")
      run.(dir, "init", "-q", "--bare", "remote.git")
      run.(File.join(dir, "remote.git"), "symbolic-ref", "HEAD", "refs/heads/main")
      run.(dir, "init", "-q", "folder")
      run.(folder, "symbolic-ref", "HEAD", "refs/heads/main")
      run.(folder, "remote", "add", "backup", "../remote.git") # not origin: no code may assume that name
      { "user.name" => "Test", "user.email" => "test@example.com" }.each { |name, value| run.(folder, "config", name, value) }
      ClaudeRuby::Text.write(File.join(folder, "a.md"), "one\n")
      run.(folder, "add", "-A")
      run.(folder, "commit", "-q", "-m", "First")
      run.(folder, "push", "-q", "-u", "backup", "main")
    end
  end

  def setup
    @environment = ENV.to_h
    @dir = Dir.mktmpdir
    empty = File.join(@dir, "gitconfig")
    File.binwrite(empty, "")
    ENV.update("GIT_CONFIG_GLOBAL" => empty, "GIT_CONFIG_NOSYSTEM" => "1")
    FileUtils.cp_r(File.join(GitSandbox.template, "."), @dir)
    @folder = File.join(@dir, "folder")
    @remote = File.join(@dir, "remote.git")
  end

  def teardown
    ENV.replace(@environment)
    FileUtils.remove_entry(@dir)
  end

  def git(*arguments, folder: @folder, input: "") = ClaudeRuby::Command.capture("git", *arguments, chdir: folder, input:).strip

  def write(name, text, folder: @folder) = ClaudeRuby::Text.write(File.join(folder, name), text)

  def commit_file(name, text, folder: @folder)
    write(name, text, folder:)
    git("add", "-A", folder:)
    git("commit", "-q", "-m", "By hand", folder:)
  end

  def head(folder = @folder) = git("rev-parse", "main", folder:)

  def remote_message = git("log", "-1", "--format=%B", "main", folder: @remote)
end
