require_relative "../gh"

module ClaudeRuby
  class Sync
    # Refuses a repository that is not private, or not on GitHub. Raises Gh::Error when gh cannot tell.
    class PrivateCheck
      # www.github.com, and ssh.github.com for networks that close the port of ssh, are github.com. A host has more than one
      # letter, unlike a drive.
      HOST = /(?:(?:www|ssh)\.(?=github\.com[:\/]))?(?<host>[\w.-]{2,})/i #: Regexp

      # The whole of an address without a user name, or USER@HOST:OWNER/NAME of ssh; every other address is refused. gh asks
      # port 443, so another port of the web, and http, can be another service; the port of ssh says nothing about that.
      ADDRESS = %r{\A(?:https://#{HOST}(?::443)?/|(?:ssh|git\+ssh|ssh\+git)://#{HOST}(?::\d+)?/|(?:[\w.+~-]+@)?#{HOST}:/?)
                   (?<name>[\w.-]+/[\w.-]+?)(?:\.git)?/?\z}x #: Regexp

      #: (Gh gh) -> void
      def initialize(gh)
        @gh = gh
      end

      #: (Repository repository) -> Array[String]
      def findings(repository)
        repository.remote_urls.filter_map do |url|
          address = ADDRESS.match(url)
          next "#{url} is not the address of a GitHub repository" unless address

          visibility = visibility_of(address)
          "#{url} is #{visibility || 'of unknown visibility'}, not private" unless visibility == "private"
        end
      end

      private

      # Over the REST API, because some places, such as a sandbox, refuse the GraphQL API of `gh repo view`. The host is
      # named, because gh would ask github.com about a repository of another host.
      #: (MatchData address) -> String?
      def visibility_of(address)
        answer = @gh.json("api", "--hostname", address[:host].to_s, "repos/#{address[:name]}")
        answer["visibility"] if answer.is_a?(Hash)
      end
    end
  end
end
