require "json"
require_relative "gh"

module ClaudeRuby
  # Waits for the next event on a pull request with `gh event listen`, so a script waits instead of polling.
  # Events are thin: read the pull request after each one, because events from before the wait are not replayed.
  class Watch
    Event = Data.define(:type, :api_url, :conclusion)

    # The events a script can wait for, by name, and the CloudEvent type gh listens to for each.
    EVENTS = {
      review: "com.github.pull_request.review.submitted.v1",
      state: "com.github.pull_request.state.changed.v1",
      head: "com.github.pull_request.head.changed.v1",
      conflict: "com.github.pull_request.merge_conflict.v1",
      checks: "com.github.pull_request.check_suite.status.changed.v1"
    }.freeze
    NAMES = EVENTS.invert.freeze
    TIMED_OUT = 8 # gh's exit status when --timeout ends the wait

    def initialize(repo, number, gh: Gh.new)
      @url = "https://github.com/#{repo}/pull/#{number}"
      @gh = gh
    end

    # Waits for the first of the named events and returns it, or nil when the timeout ("30m", "24h") ends the wait.
    # Raises ArgumentError for an unknown event name, and Gh::Error when gh fails for another reason.
    # O(e) time in the number of names, apart from the wait.
    def wait(*events, timeout:)
      line = @gh.run("event", "listen", "--resource", @url, "--event", types(events).join(","), "--timeout", timeout)
      event(JSON.parse(line.lines.first))
    rescue Gh::Error => error
      raise unless error.status == TIMED_OUT

      nil
    end

    private

    def types(events)
      raise ArgumentError, "Name at least one event: #{EVENTS.keys.join(', ')}." if events.empty?

      events.map { |name| EVENTS.fetch(name) { raise ArgumentError, "Unknown event #{name.inspect}; known: #{EVENTS.keys.join(', ')}." } }
    end

    def event(json)
      data = json.fetch("data", {})
      Event.new(NAMES.fetch(json.fetch("type")), data["api_url"], data["conclusion"])
    end
  end
end
