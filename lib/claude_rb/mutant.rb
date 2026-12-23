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
        kept = mutated.reject { |path, bytes| restored?(path, bytes, originals.fetch(path)) }.keys
        raise EditError, "#{kept.join(', ')}: changed during the run, so it still holds the mutant; undo the mutant by hand." unless kept.empty?
      end
    end

    #: (String path, String mutated, String original) -> bool
    def self.restored?(path, mutated, original)
      path = Path.from(path)
      FileLock.hold([path]) { Transaction.new({ path => original }, expected: { path => mutated }).commit }
      true
    rescue EditError, SystemCallError
      false
    end
    private_class_method :restored?
  end
end
