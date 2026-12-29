require "fileutils"
require_relative "busy"
require_relative "path"
require_relative "read_log"

module ClaudeRuby
  # Copies of files that another program is about to change, with which a change that stops half-way is taken back. No text
  # is lost: a file that nobody can explain moves into the folder of the copies, and a move never replaces a file.
  class Originals
    # Copies what is at the paths of the folder now. O(n) time in the size of the files.
    #: (String folder, String store, Array[String] paths) -> void
    def initialize(folder, store, paths)
      @folder, @paths = folder, paths
      @old, @found = %w[old found].map { |name| File.join(store, name) } #: [String, String]
      @paths.each do |path|
        from, to = [@folder, @old].map { |root| File.join(root, path) } #: [String, String]
        FileUtils.mkdir_p(folder?(@folder, path) ? to : File.dirname(to)) if Path.entry(@folder, path)
        FileUtils.copy_entry(from, to, true) if Path.file?(@folder, path)
      end
    end

    # Whether the folder has at the path what was copied: nothing, a folder, or a file of the same kind, mode and content. A
    # file that cannot be read counts as changed.
    #: (String path) -> bool
    def same?(path)
      kinds = [@folder, @old].map { |root| Path.entry(root, path)&.then { |stat| stat.directory? ? :folder : stat.mode } }
      return false if kinds.uniq.size > 1
      return true unless Path.file?(@folder, path)

      here, copy = [@folder, @old].map { |root| File.join(root, path) } #: [String, String]
      File.symlink?(here) ? File.readlink(here) == File.readlink(copy) : FileUtils.compare_file(here, copy)
    rescue SystemCallError
      false
    end

    # Puts back everything that has changed since, and returns the paths to look at: of files that were moved away, and of
    # those that cannot be put back. The block gets the changed files in one list, which can take a while to answer, and
    # returns those that the stopped change wrote. Only these are deleted, and only while they hold what they held when
    # they were asked for. One that is held or was saved meanwhile is moved. O(n) time in the size of the files.
    #: () { (Array[String] paths) -> Array[String] } -> Array[String]
    def restore
      changed = @paths.reject { |path| same?(path) }
      asked = changed.to_h { |path| [path, digest(path)] }.compact
      written = asked.empty? ? [] : yield(asked.keys) #: Array[String]
      attempt(asked.keys & written) { |path| File.delete(File.join(@folder, path)) if digest(path) == asked[path] }
      found = changed.select { |path| Path.file?(@folder, path) }
      attempt(found) { |path| move(path, @folder, @found) }
      found | attempt(changed) { |path| move(path, @old, @folder) if Path.entry(@old, path) }
    end

    private

    # The digest of the file in the folder, or nil without a file that can be read.
    #: (String path) -> Integer?
    def digest(path)
      file = File.join(@folder, path)
      ReadLog.digest(File.symlink?(file) ? File.readlink(file) : File.binread(file)) if Path.file?(@folder, path)
    rescue SystemCallError
      nil
    end

    # The paths for which the block fails.
    #: (Array[String] paths) { (String path) -> void } -> Array[String]
    def attempt(paths)
      paths.reject do |path|
        yield path
        true
      rescue SystemCallError
        false
      end
    end

    # Looks at the target again before each try, because a rename replaces a file that appears while it waits.
    #: (String path, String from, String to) -> void
    def move(path, from, to)
      target = File.join(to, path)
      Busy.retry do
        raise Errno::EEXIST, target if Path.file?(to, path)

        FileUtils.mkdir_p(File.dirname(target))
        remove_folders(target) if folder?(to, path)
        FileUtils.mv(File.join(from, path), target)
      end
    end

    # Deletes a folder that holds nothing but folders; any file in it raises a SystemCallError.
    #: (String folder) -> void
    def remove_folders(folder)
      Dir.children(folder).each { |name| remove_folders(File.join(folder, name)) if folder?(folder, name) }
      Dir.rmdir(folder)
    end

    #: (String root, String path) -> bool
    def folder?(root, path) = Path.entry(root, path)&.directory? == true
  end
end
