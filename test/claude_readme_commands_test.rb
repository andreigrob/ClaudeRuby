require "minitest/autorun"
require "open3"
require "rbconfig"
require "shellwords"
require "tmpdir"
require "claude_rb"

# Runs the `claude_rb script` examples of CLAUDE_README.md, and the Commit example,
# so the API sections cannot drift from the code.
class ClaudeReadmeCommandsTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  LIBRARY = File.join(ROOT, "lib")
  GUIDE = ClaudeRuby::Text.read(File.join(ROOT, "CLAUDE_README.md"))
  SCRIPT = /^script=\$\(claude_rb script \S+ <<'RUBY'\n(.*?)^RUBY\n\)\nruby "\$script" ([^\n]*)$/m
  FIXTURES = {
    "path/to/file" => "old text\n",
    "docs/design.md" => "```mermaid\nclassDiagram\n  A <|-- B\n```\n",
    "diagram.mmd" => "classDiagram\n  C <|-- D\n"
  }.freeze

  def scripts = GUIDE.scan(SCRIPT)

  def run_script(code, args, env: {})
    Dir.mktmpdir do |dir|
      FIXTURES.each { |name, text| ClaudeRuby::Text.write(File.join(dir, name), text) }
      ClaudeRuby::Text.write(File.join(dir, "script.rb"), code)
      output, error, status = Open3.capture3(env, RbConfig.ruby, "-I", LIBRARY, "script.rb", *Shellwords.split(args), chdir: dir)
      assert status.success?, "#{code}\nfailed: #{error}"
      yield output, dir
    end
  end

  def run_example(fragment, env: {}, &)
    code, args = scripts.find { |(text, _)| text.include?(fragment) }
    run_script(code, args, env:, &)
  end

  def test_the_guide_has_the_seven_script_examples
    assert_equal 7, scripts.size, "Update this test when a script example is added or removed."
  end

  def test_the_guide_has_no_ruby_e_command
    refute_match(/ruby (-r\w+ )?-e /, GUIDE)
  end

  def test_one_line_edit_replaces_the_text
    run_example('file.replace("old text"') do |_output, dir|
      assert_equal "new text\n", ClaudeRuby::Text.read(File.join(dir, "path/to/file"))
    end
  end

  def test_mutant_example_mutates_during_the_block_and_restores_after
    run_example("Mutant.run") do |output, dir|
      assert_equal "mutant\nold text\n", output
      assert_equal "old text\n", ClaudeRuby::Text.read(File.join(dir, "path/to/file"))
    end
  end

  # Stands in for dotnet: prints its arguments and a test summary in CRLF.
  FAKE_DOTNET = <<~'FAKE'
    $stdout.binmode
    print "args: #{ARGV.join(' ')}\r\n", "Passed!  - Failed: 0, Passed: 7\r\n"
  FAKE

  # Stands in for gh: answers with one pull request, titled by its arguments.
  FAKE_GH = 'require "json"; puts JSON.generate([{ number: 7, title: ARGV.join(" ") }])'

  # Puts a command `name` that runs `code` into the folder, which goes first on PATH.
  def fake_command(dir, name, code)
    fake = File.join(dir, "fake_#{name}.rb")
    File.binwrite(fake, code)
    if Gem.win_platform?
      File.binwrite(File.join(dir, "#{name}.bat"), "@\"#{RbConfig.ruby}\" \"#{fake}\" %*\r\n")
    else
      launcher = File.join(dir, name)
      File.binwrite(launcher, "#!/bin/sh\nexec \"#{RbConfig.ruby}\" \"#{fake}\" \"$@\"\n")
      File.chmod(0o755, launcher)
    end
    dir
  end

  def test_dotnet_example_builds_tests_and_keeps_both_logs
    Dir.mktmpdir do |bin|
      path = [fake_command(bin, "dotnet", FAKE_DOTNET), ENV.fetch("PATH")].join(File::PATH_SEPARATOR)
      run_example("Dotnet.build", env: { "PATH" => path }) do |output, dir|
        assert_equal "Passed!  - Failed: 0, Passed: 7\n", output
        build_log = ClaudeRuby::Text.read(File.join(dir, "logs/build.log"))
        assert_includes build_log, "args: build test/App.Tests/App.Tests.csproj -c Release\n", "the build must be a Release build"
        assert_includes ClaudeRuby::Text.read(File.join(dir, "logs/test.log")), "--no-build --filter FullyQualifiedName~Parsing"
      end
    end
  end

  def test_gh_example_lists_the_pull_requests
    Dir.mktmpdir do |bin|
      path = [fake_command(bin, "gh", FAKE_GH), ENV.fetch("PATH")].join(File::PATH_SEPARATOR)
      run_example("Gh.new", env: { "PATH" => path }) do |output, _dir|
        assert_equal "7 pr list --repo OWNER/REPO --json number,title\n", ClaudeRuby::Lf.lf(output)
      end
    end
  end

  def test_lines_command_prints_the_first_line
    run_example("Text.lines") do |output, _dir|
      assert_equal "old text\n", output
    end
  end

  def test_uml_check_command_counts_the_diagrams
    assert ClaudeRuby::Uml::Mmdc.command, "mmdc is not on PATH; install it with #{ClaudeRuby::Uml::Mmdc::INSTALL}"
    run_example("Uml.check") do |output, _dir|
      assert_equal "2 diagrams pass\n", output
    end
  end

  def stdout_crs(script)
    output, _error, _status = Open3.capture3(RbConfig.ruby, "-e", script, binmode: true)
    output.count("\r")
  end

  def test_stdout_in_binary_mode_writes_lf
    assert_equal 0, stdout_crs(%q($stdout.binmode; print "a\nb\n"))
  end

  def test_stdout_in_text_mode_writes_crlf_only_on_windows
    assert_equal Gem.win_platform? ? 2 : 0, stdout_crs(%q(print "a\nb\n"))
  end

  def test_commit_example_prints_no_findings
    example = GUIDE[/^## Commit\n.*?^```ruby\n(.*?)^```\n/m, 1]
    output, error, status = Open3.capture3(RbConfig.ruby, "-I", LIBRARY, "-e", example)
    assert status.success?, error
    assert_equal "0\n", output
  end
end
