require "minitest/autorun"
require "json"
require "tmpdir"
require_relative "../lib/claude_rb/usage"

class UsageTest < Minitest::Test
  FULL = '{"rate_limits":{"five_hour":{"used_percentage":37.4,"resets_at":1},"seven_day":{"used_percentage":12,"resets_at":2}}}'

  def test_full_input_gives_both_shares
    usage = ClaudeRuby::Usage.from_status(FULL)
    assert_equal "5h 37% · 7d 12%", usage.line
    assert_equal({ "used_percentage" => 37.4, "resets_at" => 1 }, usage.to_h["five_hour"])
  end

  def test_input_without_rate_limits_gives_unknown_shares
    usage = ClaudeRuby::Usage.from_status('{"model":{}}')
    assert_equal "5h ?% · 7d ?%", usage.line
    assert_equal({ "five_hour" => nil, "seven_day" => nil }, usage.to_h)
  end

  def test_empty_input_gives_unknown_shares
    assert_equal "5h ?% · 7d ?%", ClaudeRuby::Usage.from_status("\n").line
  end

  def test_one_absent_window_is_unknown_and_the_other_is_kept
    usage = ClaudeRuby::Usage.from_status('{"rate_limits":{"seven_day":{"used_percentage":83}}}')
    assert_equal "5h ?% · 7d 83%", usage.line, "an absent window must show as unknown, not end the line"
  end

  def test_save_without_any_window_keeps_the_existing_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, "usage.json")
      ClaudeRuby::Usage.from_status(FULL).save(path)
      before = File.binread(path)
      ClaudeRuby::Usage.from_status("").save(path)
      assert_equal before, File.binread(path), "a save with no known window must not erase the saved shares"
    end
  end

  def test_save_writes_the_windows_and_the_time_in_lf
    Dir.mktmpdir do |dir|
      path = File.join(dir, "usage.json")
      ClaudeRuby::Usage.from_status(FULL).save(path, time: Time.utc(2026, 12, 20, 12))
      text = File.binread(path)
      assert_equal 0, text.count("\r")
      data = JSON.parse(text)
      assert_equal "2026-12-20T12:00:00Z", data["written_at"]
      assert_equal 12, data.dig("seven_day", "used_percentage")
    end
  end
end
