require_relative "../branch"
require_relative "../tag"
require_relative "../reviews"

module ClaudeRuby
  class Push
    # Refuses a change that a chosen reviewer has not reviewed, or whose reviews have no answers. A tag, and a
    # branch that changes nothing, pass.
    class ReviewCheck
      #: (Array[String] reviewers, String? folder) -> void
      def initialize(reviewers, folder)
        raise ArgumentError, "The check reviews needs reviewers: name them under `push: reviewers:`." if reviewers.empty?
        raise ArgumentError, "The check reviews needs the folder of the reports: name it under `push: review_folder:`." unless folder

        @reviewers = reviewers
        @reviews = Reviews.new(folder) #: Reviews
        @reviews.check_reviewers(reviewers)
      end

      #: (Branch | Tag outgoing) -> Array[String]
      def findings(outgoing)
        change = outgoing.change_id
        change ? @reviews.missing(change, @reviewers) : []
      end
    end
  end
end
