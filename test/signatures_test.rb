require "minitest/autorun"
require "tmpdir"
require "claude_rb"

# Signatures reads the public method signatures of a lib/ folder and writes them as Markdown.
class SignaturesTest < Minitest::Test
  Signatures = ClaudeRuby::Signatures
  SOURCE = <<~'SOURCE'
    module ClaudeRuby
      module Shelf
        # Counts the books on a shelf. O(1).
        #: (String name) -> Integer
        def self.count(name) = name.size

        # A helper. Only private_class_method hides it.
        #: () -> void
        def self.hidden; end

        private_class_method :hidden

        # One book.
        class Book
          # The title in capitals. Used for labels.
          #: () -> String
          def title = "X"

          private

          # A secret. Only the bare private hides it.
          #: () -> String
          def secret = "Y"
        end
      end
    end
  SOURCE

  def entries
    Dir.mktmpdir do |root|
      ClaudeRuby::Text.write(File.join(root, "lib", "shelf.rb"), SOURCE)
      Signatures.scan(root)
    end
  end

  def test_owner_comes_from_the_nesting_without_the_root_module
    assert_equal [%w[Shelf .count], %w[Shelf::Book #title]], entries.map { [_1.owner, _1.name] },
                 "each entry names its enclosing module or class, below ClaudeRuby"
  end

  def test_private_methods_are_skipped
    refute_includes entries.map(&:name), "#secret", "a method after a bare private is not public"
    refute_includes entries.map(&:name), ".hidden", "a private_class_method is not public"
  end

  def test_summary_is_the_first_sentence_of_the_doc_comment
    assert_equal ["Counts the books on a shelf.", "The title in capitals."], entries.map(&:summary),
                 "the summary is the first sentence of the comment above the signature"
  end

  def test_markdown_lists_each_owner_with_its_signatures
    expected = <<~'MD'
      ### Shelf

      ```rbs
      Shelf.count: (String name) -> Integer
      ```

      - `Shelf.count`: Counts the books on a shelf.

      ### Shelf::Book

      ```rbs
      Shelf::Book#title: () -> String
      ```

      - `Shelf::Book#title`: The title in capitals.
    MD
    assert_equal expected, Signatures.markdown(entries), "one heading, rbs block and summary list per owner"
  end

  def test_region_replaces_only_the_text_between_the_markers
    text = "a\n#{Signatures::BEGIN_MARK}\nold\n#{Signatures::END_MARK}\nb\n"
    assert_equal "a\n#{Signatures::BEGIN_MARK}\nnew\n#{Signatures::END_MARK}\nb\n", Signatures.fill(text, "new\n"),
                 "fill keeps the markers and the text around them"
  end
end
