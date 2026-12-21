require "json"
require "time"
require "date"
require_relative "text"

module ClaudeRuby
  # The used shares of the 5-hour and weekly rate limits, read from the JSON that Claude Code sends to its status line command.
  class Usage
    WINDOWS = { "five_hour" => "5h", "seven_day" => "7d" }.freeze #: Hash[String, String]
    # @rbs skip
    Window = Data.define(:used_percentage, :resets_at)
    # The 5-hour block that /usage prints: its share and the countdown to its reset.
    FIVE_HOUR_PASTE = /5-hour limit\s+(\d+)%\s+Resets[^\n]*\s+in (?:(\d+)h)?\s*(?:(\d+)m)?/ #: Regexp
    # The weekly block that /usage prints: its share and the local day and time of its reset.
    WEEKLY_PASTE = /Weekly limit\s+(\d+)%\s+Resets \w+ (\d{1,2}) (\w{3}) at (\d{1,2}):(\d{2})/ #: Regexp

    attr_reader :windows #: Hash[String, Window?]

    # Reads the status line JSON; an absent window, an absent rate_limits object or empty input gives nil windows.
    # O(n) time in the input length.
    #: (String json_text) -> Usage
    def self.from_status(json_text)
      status = JSON.parse(json_text.strip.empty? ? "{}" : json_text)
      limits = status["rate_limits"] || {}
      new(WINDOWS.keys.to_h { |name| [name, window(limits[name])] })
    end

    #: (Hash[String, untyped]? data) -> Window?
    def self.window(data)
      data && Window.new(data["used_percentage"], data["resets_at"])
    end
    private_class_method :window

    # Reads the text that /usage prints, also inside a longer prompt; a block it does not hold gives a nil window.
    # O(n) time in the text length.
    #: (String text, ?now: Time) -> Usage
    def self.from_paste(text, now: Time.now)
      new("five_hour" => five_hour_paste(text, now), "seven_day" => weekly_paste(text, now))
    end

    #: (String text, Time now) -> Window?
    def self.five_hour_paste(text, now)
      match = FIVE_HOUR_PASTE.match(text) or return nil
      Window.new(match[1].to_i, now.to_i + match[2].to_i * 3600 + match[3].to_i * 60)
    end

    # The printed reset has no year: a date earlier than now belongs to the next year.
    #: (String text, Time now) -> Window?
    def self.weekly_paste(text, now)
      match = WEEKLY_PASTE.match(text) or return nil
      day, month, hour, minute = match[2].to_i, Date::ABBR_MONTHNAMES.index(match[3]), match[4].to_i, match[5].to_i
      reset = Time.local(now.year, month, day, hour, minute)
      reset = Time.local(now.year + 1, month, day, hour, minute) if reset < now
      Window.new(match[1].to_i, reset.to_i)
    end
    private_class_method :five_hour_paste, :weekly_paste

    #: (Hash[String, Window?] windows) -> void
    def initialize(windows)
      @windows = windows
    end

    #: () -> Hash[String, Hash[String, untyped]?]
    def to_h = windows.transform_values { |window| window&.to_h&.transform_keys(&:to_s) }

    # One status line, such as "5h 37% · 7d 12%"; an unknown share shows as "?".
    #: () -> String
    def line
      WINDOWS.map { |name, label| "#{label} #{windows[name]&.used_percentage&.round || "?"}%" }.join(" · ")
    end

    # True when at least one window is known.
    #: () -> bool
    def known? = windows.values.any?

    # Writes the windows and the time of writing as JSON, in LF. Without a known window, such as from a run
    # outside Claude Code, it writes nothing, so the shares saved last stay in the file.
    #: (String path, ?time: Time) -> void
    def save(path, time: Time.now)
      return unless known?

      Text.write(path, JSON.pretty_generate(to_h.merge("written_at" => time.iso8601)) + "\n")
    end
  end
end
