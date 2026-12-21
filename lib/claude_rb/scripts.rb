require_relative "text"

module ClaudeRuby
  # Scripts keeps every script that is run: one folder per project under a root folder, and a file name
  # that starts with the time it was written, so the folder lists the scripts in the order they ran.
  module Scripts
    # The environment variable that names the root folder.
    ROOT = "CLAUDE_RB_SCRIPTS" #: String
    # The folder of scripts that serve several projects; they are named by purpose, without a time.
    SHARED = "lib" #: String
    NAME = /\A[a-z0-9]+(?:-[a-z0-9]+)*\z/ #: Regexp
    PROJECT = /\A(?!\.+\z)[\w.-]+\z/ #: Regexp

    # Writes text to a new script of the project and returns its path. `target` is "PROJECT/PURPOSE",
    # with the purpose in kebab case. Raises ArgumentError for a malformed target or a missing root, and
    # EditError when the name exists. O(n) time in the length of the text.
    #: (String target, String text, ?root: String, ?time: Time) -> String
    def self.save(target, text, root: ENV.fetch(ROOT) { raise ArgumentError, "Set #{ROOT} to the scripts folder." }, time: Time.now)
      path(target, root:, time:).tap { |script| Text.create(script, text) }
    end

    # Returns the path of the script that save would write. O(1) time.
    #: (String target, root: String, time: Time) -> String
    def self.path(target, root:, time:)
      project, purpose = target.split("/", 2)
      unless project&.match?(PROJECT) && purpose&.match?(NAME)
        raise ArgumentError, "#{target.inspect}: write PROJECT/PURPOSE, with the purpose in kebab case, such as gsharp/add-tests."
      end
      raise ArgumentError, "#{SHARED}/ holds shared scripts named by purpose: create them with `claude_rb create`." if project == SHARED

      File.join(root, project, "#{time.strftime('%Y%m%d-%H%M%S')}-#{purpose}.rb")
    end

    private_class_method :path
  end
end
