require_relative "../branch"
require_relative "../tag"
require_relative "../reviews"

module ClaudeRuby
  class Push
    # Refuses a change that a chosen reviewer has not reviewed, or whose reviews have no answers. A tag, and a
    # branch that changes nothing, pass.
    class ReviewCheck
      # A relative folder starts in `base`.
      #: (Array[String] reviewers, String? folder, String base) -> void
      def initialize(reviewers, folder, base)
        raise ArgumentError, "The check reviews needs reviewers: name them under `push: reviewers:`." if reviewers.empty?
        raise ArgumentError, "The check reviews needs the folder of the reports: name it under `push: review_folder:`." unless folder

        @reviewers = reviewers
        @folder = folder
        @base = base
        Reviews.new(folder).check_reviewers(reviewers)
      end

      #: (Branch | Tag outgoing) -> Array[String]
      def findings(outgoing)
        change = outgoing.change_id
        change ? Reviews.missing(@folder, change, @reviewers, base: @base) : []
      end
    end
  end
end
