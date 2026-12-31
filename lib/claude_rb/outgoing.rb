require_relative "repository"

module ClaudeRuby
  # What Push sends: a branch or a tag, to the remote that the settings of Git name for a push. The commits are read
  # once, so what is checked is what is sent.
  class Outgoing < Repository
    # The flag of `git push --porcelain` for a remote branch or tag that already is what the push would send.
    UP_TO_DATE = "=" #: String
    # The object formats of Git, by the number of hexadecimal digits of an ID.
    FORMATS = { 40 => "sha1", 64 => "sha256" }.freeze #: Hash[Integer, String]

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
    def remote_name = Repository.without_credentials(@remote)

    # Sends one commit or tag and nothing else, never forced, then asks the same addresses whether they have it.
    #: (String source, String target) -> void
    def send_ref(source, target)
      git(*PUSH, submodule_option, "-q", @remote, "#{source}:#{target}")
      other = missing_states("#{source}:#{target}")
      raise Error, "#{@folder}: after the push, #{remote_name} does not have #{source} at #{target}: #{other.join('; ')}." unless other.empty?
    end

    # The commit of a branch of a remote, which counts as published.
    #: (String base) -> String
    def base_commit(base)
      name = ask("rev-parse", "--symbolic-full-name", "--verify", base, problem: "the base branch #{base} is not known; run git fetch")
      raise Error, "#{@folder}: the base #{base} is not a branch of a remote#{"; name one such as #{@remote}/#{File.basename(base)}" if named_remote?}." unless name.start_with?("refs/remotes/")

      ask("rev-parse", "--verify", "#{name}^{commit}", problem: "the base branch #{base} has no commit")
    end

    # What a push would still change, one line per address and branch. The "+" makes Git report a remote that has moved as a
    # state and not as a failure; a dry run changes nothing. An empty remote does not show its object format before
    # the push, so Git can refuse this question for it.
    #: (*String refspecs) -> Array[String]
    def missing_states(*refspecs)
      ask(*PUSH, "--no-recurse-submodules", "--dry-run", "--porcelain", "--no-verify", @remote, *refspecs.map { |refspec| "+#{refspec}" },
          problem: "what #{remote_name} has after the push cannot be read")
        .lines(chomp: true).select { |line| line.include?("\t") }.map { |line| line.tr("\t", " ") }.reject { |state| state.start_with?(UP_TO_DATE) }
    end

    # The commits that some address of the push has on none of its branches now, each with its parents. A tracking
    # branch does not count: it can outlive its remote branch, and it belongs to the address of a fetch.
    #: (Array[String] commits, Hash[String, Array[String]] heads, ?published: Array[String]) -> Array[Array[String]]
    def new_commits(commits, heads, published: [])
      heads.values.flat_map do |ids|
        wanted = commits + [*published, *ids].map { |id| "^#{id}" }
        git(*local_only, "rev-list", "--parents", "--ignore-missing", "--stdin", input: wanted.map { |line| "#{line}\n" }.join).lines.map(&:split)
      end.uniq
    end

    # In a partial clone, Git gets each object that it lacks by a download of its own, also to answer whether the clone
    # has it. The option is asked for only there, because an older Git does not know it.
    #: () -> Array[String]
    def local_only
      partial = git_bytes("config", "--list", "--name-only").match?(/^(?:remote\..*\.promisor|extensions\.partialclone)$/n)
      partial ? ["--no-lazy-fetch"] : []
    end

    # What to do about a shallow clone, which cannot tell whether a branch has an older commit, and which a remote can
    # refuse; nil for a whole clone.
    #: () -> String?
    def missing_history = ("run git fetch --unshallow, because this clone lacks a part of the history" if git("rev-parse", "--is-shallow-repository").strip == "true")

    # The IDs that the branches, or the references of the given kinds, have now, for each address of the push.
    #: (?Array[String] kinds) -> Hash[String, Array[String]]
    def remote_heads(kinds = ["--heads"]) = remote_refs(kinds).transform_values(&:values)

    # The references of the given kinds with their IDs, for each address of the push. The commit of a tag is left out:
    # Git knows it by the tag, and a remote can refuse to send it by its own ID.
    #: (Array[String] kinds) -> Hash[String, Hash[String, String]]
    def remote_refs(kinds)
      push_addresses.to_h do |address|
        lines = git_bytes(*at(address, "ls-remote", *kinds)).force_encoding(Encoding::UTF_8).scrub.lines(chomp: true)
                                                          .reject { |line| line.end_with?("^{}") }
        refs = lines.to_h do |line|
          id, ref = line.split("\t", 2)
          [ref.to_s, id.to_s] #: [String, String]
        end
        check_format(address, refs.each_value.first)
        [address, refs]
      end
    rescue Command::Failure => error
      raise Error, "#{@folder}: the branches of #{remote_name} cannot be read (git: #{error.reason})."
    end

    # Refuses an address whose IDs have another object format than the clone, before any work, because Git refuses each
    # push between the two. A remote without references of the asked kinds shows no ID, and ls-remote names no format
    # for it, so it passes.
    #: (String address, String? id) -> void
    def check_format(address, id)
      theirs = FORMATS[id.to_s.size]
      return unless theirs

      ours = ask("rev-parse", "--show-object-format", problem: "the object format of the clone cannot be read")
      return if theirs == ours

      raise Error, "#{@folder}: #{Repository.without_credentials(address)} keeps its objects in #{theirs} and this clone in #{ours}; " \
                   "create the remote with the format of the clone, such as git init --bare --object-format=#{ours}."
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
        git(*at(address, *FETCH, "--stdin"), input: ids.map { |id| "#{id}\n" }.join)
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
