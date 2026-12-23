require "minitest/autorun"
require "rbconfig"
require "tmpdir"
require "claude_rb"

class DotnetTest < Minitest::Test
  Dotnet = ClaudeRuby::Dotnet
  # Stands in for dotnet: prints its arguments and a summary in CRLF, and exits 1 when the arguments name "fail".
  FAKE = <<~'RUBY_FAKE'
    $stdout.binmode
    print "args: #{ARGV.join(' ')}\r\n", "line 2\r\n", "Passed!  - Failed: 0, Passed: 7\r\n"
    exit(ARGV.any? { |arg| arg.include?("fail") } ? 1 : 0)
  RUBY_FAKE

  def setup
    @dir = Dir.mktmpdir
    @fake = File.join(@dir, "fake.rb")
    File.binwrite(@fake, FAKE)
    @command = [RbConfig.ruby, @fake]
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def log = File.join(@dir, "out.log")

  def test_build_runs_a_release_build_and_saves_the_log_in_lf
    result = Dotnet.build("app.csproj", log:, command: @command)
    assert result.success?
    assert_includes File.binread(log), "args: build app.csproj -c Release\n"
    assert_equal 0, File.binread(log).count("\r"), "the log must be saved in LF"
  end

  def test_test_runs_without_build_with_filter_and_trx
    result = Dotnet.test("t.csproj", filter: "Name~X", trx: File.join(@dir, "t.trx"), log:, command: @command)
    assert_match(/test t\.csproj -c Release --no-build --filter Name~X --logger trx;LogFileName=/, result.log)
    assert_equal "Passed!  - Failed: 0, Passed: 7", result.summary
  end

  def test_a_failure_is_a_result_not_an_exception
    result = Dotnet.build("fail.csproj", log:, command: @command)
    refute result.success?
    assert_equal 1, result.status
  end

  def test_the_configuration_can_be_chosen
    build = Dotnet.build("app.csproj", log:, configuration: "Debug", command: @command)
    test = Dotnet.test("t.csproj", filter: "X", trx: "t.trx", log:, configuration: "Debug", command: @command)
    assert_includes build.log, "build app.csproj -c Debug\n"
    assert_includes test.log, "test t.csproj -c Debug --no-build"
  end

  def test_a_missing_program_is_named_with_a_fix
    error = assert_raises(ClaudeRuby::Command::Missing) { Dotnet.build("app.csproj", log:, command: ["no-such-dotnet"]) }
    assert_equal "no-such-dotnet was not found; install it, or add its folder to PATH.", error.message
  end
end
