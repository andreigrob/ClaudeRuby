require "digest"
require "tmpdir"
require_relative "errors"
require_relative "path"
require_relative "config"

module ClaudeRuby
  # Holds files for the length of an edit, so that programs that use this gem wait for each other. The lock is
  # advisory, on one empty file per edited file in the user's temporary folder; the system releases it when a
  # process ends. Threads wait for each other too, and a thread that holds a file can take it again.
  module FileLock
    TIMEOUT = 30 #: Integer
    PAUSE = 0.01 #: Float
    HELD = :claude_rb_file_locks #: Symbol

    # Waits for every file, yields, and returns the block's value. Files are taken in sorted order, so two groups
    # cannot block each other. Raises EditError when a file stays held longer than `text: lock_timeout` seconds.
    # The limit holds for the whole group. O(k log k) time for k files, without the waiting.
    #: [T] (Array[String] paths) { () -> T } -> T
    def self.hold(paths)
      held = held_here
      start = now
      # Two files can have the same identity; they then share a lock, which costs only a wait.
      wanted = paths.to_h { |path| [Path.identity(path), path] }.except(*held.keys).sort
      begin
        wanted.each { |identity, path| held[identity] = acquire(identity, path, start) }
        yield
      ensure
        wanted.each { |identity, _| held.delete(identity)&.close }
      end
    end

    #: () -> Hash[String, File]
    def self.held_here
      thread = Thread.current
      thread.thread_variable_set(HELD, {}) unless thread.thread_variable?(HELD)
      thread.thread_variable_get(HELD)
    end

    # The settings are read only when the file is held, so a broken settings file can still be repaired by an edit.
    #: (String identity, String path, Float start) -> File
    def self.acquire(identity, path, start)
      file = File.open(File.join(folder, Digest::SHA256.hexdigest(identity)), File::RDWR | File::CREAT, 0o600)
      return file if file.flock(File::LOCK_EX | File::LOCK_NB)

      limit = Config.for(path, "text")["lock_timeout"] || TIMEOUT
      deadline = start + limit
      until file.flock(File::LOCK_EX | File::LOCK_NB)
        raise EditError, "#{path}: another edit holds it for more than #{limit} s; run the edit again later, or raise `text: lock_timeout`." if now > deadline

        sleep PAUSE
      end
      file
    rescue StandardError
      file&.close
      raise
    end

    # A folder of this user only: on a shared temporary folder, another user must not hold or replace the locks.
    #: () -> String
    def self.folder
      path = File.join(Dir.tmpdir, "claude_rb-locks-#{Process.uid}")
      begin
        Dir.mkdir(path, 0o700)
      rescue Errno::EEXIST
        raise EditError, "#{path}: belongs to another user; remove it, or set TMPDIR to a folder of your own." unless File.lstat(path).then { |stat| stat.directory? && stat.owned? }
      end
      path
    end

    #: () -> Float
    def self.now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    private_class_method :held_here, :acquire, :folder, :now
  end
end
