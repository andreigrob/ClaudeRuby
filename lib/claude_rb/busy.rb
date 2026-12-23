module ClaudeRuby
  # Windows refuses to read a file while it is replaced, and to replace a file while a program reads it. Both
  # last a moment, so the access is tried again for a second; then the system's error is raised.
  module Busy
    LIMIT = 1.0 #: Float
    PAUSE = 0.01 #: Float

    #: [T] () { () -> T } -> T
    def self.retry
      deadline = now + LIMIT
      begin
        yield
      rescue Errno::EACCES
        raise if now > deadline

        sleep PAUSE
        retry
      end
    end

    #: () -> Float
    def self.now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    private_class_method :now
  end
end
