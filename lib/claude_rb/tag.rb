require_relative "outgoing"

module ClaudeRuby
  # An annotated tag as it is pushed: its commit is on a branch of the remote, where the checks of that branch saw it.
  # It needs no checked-out branch.
  class Tag < Outgoing
    #: (String folder, String name) -> void
    def initialize(folder, name)
      super(folder)
      @name = name
      kind = ask("cat-file", "-t", target, problem: "there is no tag #{name}")
      raise Error, "#{@folder}: #{name} is not an annotated tag; make it with git tag -a." unless kind == "tag"

      @id = git("rev-parse", target).strip #: String
      @commit = ask("rev-parse", "--verify", "#{@id}^{commit}", problem: "the tag #{name} does not name a commit") #: String
    end

    # A tag changes no file, so it needs no review.
    #: () -> nil
    def change_id = nil

    # Every line of the tag, and of a tag that it names, with its place.
    #: () -> Array[[String, String]]
    def outgoing_lines = lines_of(@id, "the tag #{@name}")

    # Pushes the tag, never forced, and returns its ID. Raises Error unless a branch at every address of the remote has
    # its commit. The commits of branches that the clone does not have are fetched only when they can decide that.
    #: () -> String
    def push
      heads = remote_heads
      fetch_unknown(heads) unless published?(heads)
      raise Error, "#{@folder}: no branch of #{remote_name} has the commit of #{@name}; #{["push the branch first", *missing_history].join(", or ")}." unless published?(heads)

      send_ref(@id, target)
      @id
    end

    private

    # A tag does not depend on the work tree.
    #: () -> bool
    def needs_branch? = false

    #: () -> String
    def target = "refs/tags/#{@name}"

    #: (Hash[String, Array[String]] heads) -> bool
    def published?(heads) = new_commits([@commit], heads).empty?

    #: (String id, String name) -> Array[[String, String]]
    def lines_of(id, name)
      text = git_bytes("cat-file", "tag", id)
      lines = numbered(text, name)
      inner = text[/\Aobject (\h+)\ntype tag$/, 1]
      inner ? lines + lines_of(inner, "a tag inside the tag #{@name}") : lines
    end
  end
end
