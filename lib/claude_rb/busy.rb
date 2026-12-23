module ClaudeRuby
  # Windows refuses to read a file while it is replaced, and to replace a file while a program reads it. Both
  # last a moment, so the access is tried again for about a second; then the system's error is raised.
  module Busy
    ATTEMPTS = 100 #: Integer
    PAUSE = 0.01 #: Float

    #: [T] () { () -> T } -> T
    def self.retry
      attempts = 0
      begin
        yield
      rescue Errno::EACCES
        raise if (attempts += 1) >= ATTEMPTS

        sleep PAUSE
        retry
      end
    end
  end
end
