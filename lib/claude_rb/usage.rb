require "json"
require "time"
require_relative "text"

module ClaudeRuby
  # The used shares of the 5-hour and weekly rate limits, read from the JSON that Claude Code sends to its status line command.
  class Usage
    WINDOWS = { "five_hour" => "5h", "seven_day" => "7d" }.freeze
    Window = Data.define(:used_percentage, :resets_at)

    attr_reader :windows

    # Reads the status line JSON; an absent window, an absent rate_limits object or empty input gives nil windows.
    # O(n) time in the input length.
    def self.from_status(json_text)
      status = json_text.strip.empty? ? {} : JSON.parse(json_text)
      limits = status["rate_limits"] || {}
      new(WINDOWS.keys.to_h { |name| [name, window(limits[name])] })
    end

    def self.window(data)
      data && Window.new(data["used_percentage"], data["resets_at"])
    end
    private_class_method :window

    def initialize(windows)
      @windows = windows
    end

    def to_h = windows.transform_values { |window| window&.to_h&.transform_keys(&:to_s) }

    # One status line, such as "5h 37% · 7d 12%"; an unknown share shows as "?".
    def line
      WINDOWS.map { |name, label| "#{label} #{windows[name]&.used_percentage&.round || "?"}%" }.join(" · ")
    end

    # True when at least one window is known.
    def known? = windows.values.any?

    # Writes the windows and the time of writing as JSON, in LF. Without a known window, such as from a run
    # outside Claude Code, it writes nothing, so the shares saved last stay in the file.
    def save(path, time: Time.now)
      return unless known?

      Text.write(path, JSON.pretty_generate(to_h.merge("written_at" => time.iso8601)) + "\n")
    end
  end
end
