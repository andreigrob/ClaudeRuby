require_relative "repository"

module ClaudeRuby
  # What Push sends: a branch or a tag, to the remote that the settings of Git name for a push. The commits are read
  # once, so what is checked is what is sent.
  class Outgoing < Repository
    # The flag of `git push --porcelain` for a remote branch or tag that already is what the push would send.
    UP_TO_DATE = "=" #: String
    FETCH = %w[fetch -q --no-tags --no-prune --no-prune-tags --no-recurse-submodules --no-write-fetch-head --stdin].freeze #: Array[String]

    #: (String folder) -> void
    def initialize(folder)
      super
      @remote = push_remote #: String
    end

    private

    # What is pushed for the first time has no upstream, and a push makes no commit, so it needs no author.
    #: () -> void
    def check_commit = nil

    #: () -> String
    def remote = @remote

    # The remote as a message shows it: an address can hold a password.
    #: () -> String
    def remote_name = @remote.sub(CREDENTIALS, "")

    # Sends one commit or tag and nothing else, never forced, then asks the same addresses whether they have it.
    #: (String source, String target) -> void
    def send_ref(source, target)
      git(*PUSH, submodule_option, "-q", @remote, "#{source}:#{target}")
      other = push_states("#{source}:#{target}").reject { |state| state.start_with?(UP_TO_DATE) }
      raise Error, "#{@folder}: after the push, #{remote_name} does not have #{source} at #{target}: #{other.join('; ')}." unless other.empty?
    end

    # What a push would still change, one line per address. The "+" makes Git report a remote that has moved as a
    # state and not as a failure; a dry run changes nothing.
    #: (String refspec) -> Array[String]
    def push_states(refspec)
      git(*PUSH, "--no-recurse-submodules", "--dry-run", "--porcelain", "--no-verify", @remote, "+#{refspec}")
        .lines(chomp: true).select { |line| line.include?("\t") }.map { |line| line.tr("\t", " ") }
    end

    # The commits that some address of the push has on none of its branches now, each with its parents. A tracking
    # branch does not count: it can outlive its remote branch, and it belongs to the address of a fetch.
    #: (String commit, Hash[String, Array[String]] heads, ?published: Array[String]) -> Array[Array[String]]
    def new_commits(commit, heads, published: [])
      heads.values.flat_map do |ids|
        known = [*published, *ids].map { |id| "^#{id}\n" }
        git(*local_only, "rev-list", "--parents", "--ignore-missing", "--stdin", input: "#{commit}\n#{known.join}").lines.map(&:split)
      end.uniq
    end

    # In a partial clone, Git gets each object that it lacks by a download of its own, also to answer whether the clone
    # has it. The option is asked for only there, because an older Git does not know it.
    #: () -> Array[String]
    def local_only
      partial = git_bytes("config", "--list", "--name-only").match?(/^(?:remote\..*\.promisor|extensions\.partialclone)$/n)
      partial ? ["--no-lazy-fetch"] : []
    end

    # The IDs that the branches, or the references of the given kinds, have now, for each address of the push. The
    # commit of a tag is left out: Git knows it by the tag, and a remote can refuse to send it by its own ID.
    #: (?Array[String] kinds) -> Hash[String, Array[String]]
    def remote_heads(kinds = ["--heads"])
      push_addresses.to_h do |address|
        [address, git_bytes(*at(address, "ls-remote", *kinds)).lines.reject { |line| line.end_with?("^{}\n") }.map { |line| line.split.first.to_s }]
      end
    rescue Command::Failure => error
      raise Error, "#{@folder}: the branches of #{remote_name} cannot be read (git: #{error.reason})."
    end

    # Gets the commits of the heads that the clone does not have, so that new_commits knows what the remote has, and
    # returns whether there were any. It asks for these commits alone, and changes no reference of the clone, whatever
    # the settings for a fetch are: they can remove local tags. O(n) network questions for n addresses with such commits.
    #: (Hash[String, Array[String]] heads) -> bool
    def fetch_unknown(heads)
      unknown = heads.transform_values do |ids|
        git(*local_only, "cat-file", "--batch-check=%(objectname)", input: ids.map { |id| "#{id}\n" }.join).scan(/^\h+(?= missing$)/)
      end
      unknown.reject { |_, ids| ids.empty? }.each do |address, ids|
        git(*at(address, *FETCH), input: ids.map { |id| "#{id}\n" }.join)
      end.any?
    end

    # A command of Git with the address as its last argument. A remote is asked by its name where that leads to the
    # address, so its settings hold. Git expands an alias in every other text, so a rule of its own keeps an address
    # that is expanded already; the setting cannot name an address with "=".
    #: (String address, *String command) -> Array[String]
    def at(address, *command)
      return [*command, @remote] if named_remote? && git("remote", "get-url", @remote).strip == address

      rule = address.include?("=") ? [] : ["-c", "url.#{address}.insteadOf=#{address}"] #: Array[String]
      [*rule, *command, address]
    end

    #: () -> String?
    def configured_remote = setting("branch.#{@branch}.pushRemote") || setting("remote.pushDefault")

    # Where Git pushes a branch: the configured push remote, the remote of an upstream with the same name, the only
    # remote, or origin. An upstream with another name, such as origin/main of a new topic branch, is its base.
    #: () -> String
    def push_remote
      remotes = git("remote").split("\n")
      upstream = setting("branch.#{@branch}.merge") == "refs/heads/#{@branch}" ? setting("branch.#{@branch}.remote") : nil
      chosen = configured_remote || upstream
      chosen ||= remotes.one? ? remotes.first : remotes.find { |name| name == "origin" }
      return chosen if chosen

      raise Error, "#{@folder}: #{remotes.empty? ? 'there is no remote; run git remote add' : 'several remotes; name one with git config remote.pushDefault'} NAME#{' URL' if remotes.empty?}."
    end
  end
end
