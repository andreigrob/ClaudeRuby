require_relative "../gh"

module ClaudeRuby
  class Sync
    # Refuses a GitHub repository that is not private. Raises Gh::Error when gh cannot tell.
    class PrivateCheck
      #: (Gh gh) -> void
      def initialize(gh)
        @gh = gh
      end

      #: (Repository repository) -> Array[String]
      def findings(repository)
        repository.remote_urls.filter_map do |url|
          visibility = @gh.json("repo", "view", url, "--json", "visibility").fetch("visibility")
          "#{url} is #{visibility.downcase}, not private" unless visibility == "PRIVATE"
        end
      end
    end
  end
end
