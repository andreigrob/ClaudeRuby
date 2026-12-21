require "minitest/autorun"
require "json"
require "tmpdir"
require_relative "../lib/claude_rb/usage"

class UsageTest < Minitest::Test
  FULL = '{"rate_limits":{"five_hour":{"used_percentage":37.4,"resets_at":1},"seven_day":{"used_percentage":12,"resets_at":2}}}'
PASTE = "5-hour limit\n13%\nResets at 19:40\nin 4h 35m\nWeekly limit\n83%\nResets Tue 22 Dec at 14:00\n"
NOW = Time.local(2026, 12, 21, 15, 5)

def test_paste_gives_both_shares_and_their_resets
  usage = ClaudeRuby::Usage.from_paste(PASTE, now: NOW)
  assert_equal "5h 13% · 7d 83%", usage.line
  assert_equal (NOW + (4 * 60 + 35) * 60).to_i, usage.windows["five_hour"].resets_at, "the 5-hour reset is now plus the countdown"
  assert_equal Time.local(2026, 12, 22, 14, 0).to_i, usage.windows["seven_day"].resets_at, "the weekly reset is the printed local time"
end

def test_weekly_reset_before_now_falls_in_the_next_year
  paste = PASTE.sub("Tue 22 Dec", "Tue 5 Jan")
  usage = ClaudeRuby::Usage.from_paste(paste, now: Time.local(2026, 12, 30, 9, 0))
  assert_equal Time.local(2027, 1, 5, 14, 0).to_i, usage.windows["seven_day"].resets_at, "a reset date earlier than now belongs to the next year"
end

def test_countdown_of_minutes_only
  usage = ClaudeRuby::Usage.from_paste(PASTE.sub("in 4h 35m", "in 35m"), now: NOW)
  assert_equal (NOW + 35 * 60).to_i, usage.windows["five_hour"].resets_at
end

def test_paste_inside_other_prompt_text
  usage = ClaudeRuby::Usage.from_paste("Check the usage.\n\n#{PASTE}\nThen continue.", now: NOW)
  assert_equal "5h 13% · 7d 83%", usage.line
end

def test_prompt_without_a_paste_gives_no_window
  refute ClaudeRuby::Usage.from_paste("Annotate all code.", now: NOW).known?, "a prompt without /usage output must not change the saved shares"
end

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
