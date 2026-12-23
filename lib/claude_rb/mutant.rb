require_relative "text"

module ClaudeRuby
  # Applies mutants to files for the length of a block, to prove that a check fails without the code it tests.
  module Mutant
    # One mutation: in `path`, the text `from` (which must occur exactly once) becomes `to`.
    # @rbs skip
    Change = Data.define(:path, :from, :to)

    # Applies every change in one all-or-nothing edit, yields, and returns the block's value.
    # The files get their original bytes back afterwards, also when the block raises. They are not locked during
    # the block: a file that another program changed meanwhile keeps that change, and EditError names it.
    # O(total size of the files) time and space.
    #: [T] (Array[Change] changes) { () -> T } -> T
    def self.run(changes)
      originals = {} #: Hash[String, String]
      mutated = {} #: Hash[String, String]
      Text.edit_all(*changes.map(&:path).uniq) do |files|
        originals = files.transform_values(&:content)
        changes.each { |change| files.fetch(change.path).replace(change.from, change.to) }
        mutated = files.transform_values(&:content)
      end
      begin
        yield
      ensure
        problems = mutated.filter_map { |path, bytes| restore(path, bytes, originals.fetch(path)) }
        raise EditError, "#{problems.join(' ')} Undo the mutant by hand." unless problems.empty?
      end
    end

    # Puts the original back, also when the run removed the file or has put it back itself; returns why it could not.
    #: (String path, String mutated, String original) -> String?
    def self.restore(path, mutated, original)
      path = Path.from(path)
      FileLock.hold([path]) do
        current = Path.bytes(path)
        next if current == original.b
        next "#{path}: changed during the run, so that change is kept and the mutant can still be in it." unless [mutated.b, nil].include?(current)

        put_back(path, current, original)
      end
    rescue EditError, SystemCallError => error
      "#{path}: not restored, so it still holds the mutant (#{error.message})."
    end

    # A program that the run started can still have the file open; Windows then refuses the rename, but not the write.
    #: (String path, String? current, String original) -> nil
    def self.put_back(path, current, original)
      Transaction.new({ path => original }, expected: { path => current }).commit
      nil
    rescue Errno::EACCES
      mode = File.stat(path).mode
      File.chmod(mode | 0o200, path)
      File.binwrite(path, original)
      File.chmod(mode, path)
      nil
    end
    private_class_method :restore, :put_back
  end
end
