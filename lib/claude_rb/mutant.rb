require_relative "text"

module ClaudeRuby
  # Applies mutants to files for the length of a block, to prove that a check fails without the code it tests.
  module Mutant
    # One mutation: in `path`, the text `from` (which must occur exactly once) becomes `to`.
    # @rbs skip
    Change = Data.define(:path, :from, :to)

    # Applies every change in one all-or-nothing edit, yields, and returns the block's value.
    # The files get their original bytes back afterwards, also when the block raises.
    # O(total size of the files) time and space.
    #: [T] (Array[Change] changes) { () -> T } -> T
    def self.run(changes)
      originals = changes.map(&:path).uniq.to_h { |path| [path, File.binread(path)] }
      Text.edit_all(*originals.keys) do |files|
        changes.each { |change| files.fetch(change.path).replace(change.from, change.to) }
      end
      begin
        yield
      ensure
        originals.each { |path, bytes| File.binwrite(path, bytes) }
      end
    end
  end
end
