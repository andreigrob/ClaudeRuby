require "minitest/autorun"
require "open3"
require "rbconfig"
require "tmpdir"
require "claude_rb"

# Saved scripts: one folder per project, time-stamped names, and the `claude_rb script` subcommand.
class ScriptsTest < Minitest::Test
  Scripts = ClaudeRuby::Scripts
  EXE = File.expand_path("../exe/claude_rb", __dir__)
  LIBRARY = File.expand_path("../lib", __dir__)
  TIME = Time.new(2026, 12, 19, 14, 30, 5)

  def setup
    @root = Dir.mktmpdir
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def save(target, text = "puts 1\n")
    Scripts.save(target, text, root: @root, time: TIME)
  end

  def test_save_writes_a_time_stamped_script_in_the_project_folder
    path = save("demo/add-tests", "puts 1\r\n")
    assert_equal File.join(@root, "demo", "20261219-143005-add-tests.rb"), path
    assert_equal "puts 1\n", File.binread(path)
  end

  def test_save_refuses_an_existing_name
    save("demo/add-tests")
    assert_raises(ClaudeRuby::EditError) { save("demo/add-tests", "puts 2\n") }
    assert_equal "puts 1\n", File.binread(File.join(@root, "demo", "20261219-143005-add-tests.rb"))
  end

  def test_save_refuses_a_purpose_that_is_not_kebab_case
    ["demo/Add_Tests", "demo/", "add-tests", "demo/../x"].each do |target|
      assert_raises(ArgumentError, target) { save(target) }
    end
  end

  def test_save_keeps_the_script_inside_the_root
    ["../demo/add-tests", "./add-tests"].each do |target|
      assert_raises(ArgumentError, target) { save(target) }
    end
  end

  def test_save_refuses_the_shared_folder
    error = assert_raises(ArgumentError) { save("lib/check-lf") }
    assert_includes error.message, "claude_rb create"
  end

  def run_script_command(environment)
    Open3.capture3(environment, RbConfig.ruby, "-I", LIBRARY, EXE, "script", "demo/say-hello",
                   stdin_data: "puts 'hello'\n", binmode: true)
  end

  def test_command_script_without_a_root_saves_under_scripts_in_the_current_folder
    out, error, status = Open3.capture3({ Scripts::ROOT => nil }, RbConfig.ruby, "-I", LIBRARY, EXE, "script", "demo/say-hello",
                                        stdin_data: "puts 'hello'\n", binmode: true, chdir: @root)
    assert status.success?, error
    assert_equal [File.basename(out.chomp)], Dir.children(File.join(@root, "scripts", "demo"))
  end

  def test_command_script_prints_a_refusal_on_one_line
    _out, error, status = Open3.capture3({ Scripts::ROOT => @root }, RbConfig.ruby, "-I", LIBRARY, EXE, "script", "lib/check-lf",
                                         stdin_data: "", binmode: true)
    assert_equal 1, status.exitstatus
    assert_equal ["claude_rb script: lib/ holds shared scripts named by purpose: create them with `claude_rb create`."],
                 error.lines(chomp: true)
  end

  def test_command_script_prints_the_path_of_the_saved_script
    out, error, status = run_script_command({ Scripts::ROOT => @root })
    assert status.success?, error
    path = out.chomp
    assert_match(%r{/demo/\d{8}-\d{6}-say-hello\.rb\z}, path)
    assert_equal "hello", Open3.capture2(RbConfig.ruby, path).first.chomp
  end
end
