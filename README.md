# ClaudeRuby

Ruby helpers for coding agents such as Claude Code: safe file edits, Mermaid design checks, commit-message checks, and GitHub drafts that are checked before they are sent.

```sh
gem install claude_rb
```

The gem is `claude_rb`, the module is `ClaudeRuby`. (The name `claude_ruby` is too close to the existing `claude-ruby` gem, which is not related.)

```ruby
require "claude_rb"

ClaudeRuby::Text.edit("CHANGELOG.md") { |file| file.replace("## Unreleased", "## 1.0.0") }
puts ClaudeRuby::Uml.check(["docs/design.md"])     # renders and reviews every Mermaid diagram
puts ClaudeRuby::Draft.read("pr-body.md").findings # first person, attribution lines, placeholders
```

| Part | What it does |
|---|---|
| `Text`, `Buffer` | Edits a file with exact anchors and literal replacements, never converts the newlines of a file, writes all changes at once or none, and keeps the changes that other programs make at the same time. |
| `Command`, `Diff` | Runs a program and returns its output as LF text, and compares two texts line by line. |
| `Scripts` | `claude_rb script PROJECT/PURPOSE` keeps every script that ran, under a time-stamped name. |
| `Uml` | Renders Mermaid diagrams with the Mermaid CLI, and reviews class diagrams: cycles, layers, duplicate methods, size limits. |
| `Words`, `Commit` | Text rules and commit-message rules, with the `claude_rb commit-msg` git hook. |
| `Draft`, `PR`, `Issue`, `Gh` | Checks GitHub text before `gh` sends it, reads pull request bodies back, and handles review threads. |
| `Watch` | Waits for the next review, check result or change of a pull request. |
| `Sync`, `Repository`, `Secrets` | `claude_rb sync FOLDER` commits and pushes what changed in any Git repository, after the checks that it chooses. |
| `Backup` | `claude_rb backup FOLDER REMOTE` copies every branch and the uncommitted changes of every worktree to a remote, and changes nothing in the clone. |
| `Push`, `Branch`, `Tag`, `Reviews` | `claude_rb push FOLDER` pushes a branch to the branch of its name after its checks, which can ask for reviews of the change, and confirms it on the remote. |
| `Dotnet` | Builds and tests a .NET project, and keeps the whole log. |
| `Mutant` | Changes code for the length of a test run, to prove that a check fails without it. |
| `Usage` | Reads the rate-limit shares of Claude Code. |
| `Config` | Reads `.claude_rb.yml`, the optional file that changes the defaults of the other parts. |

The full guide for agents, with every rule and example, is [CLAUDE_README.md](CLAUDE_README.md). Load it into an agent's instructions; in Claude Code, add `@path/to/CLAUDE_README.md` to `CLAUDE.md`.

## API

The public methods with their RBS signatures, generated from the inline types in `lib/` by `rake docs`:

<!-- signatures:begin -->
### Backup

```rbs
Backup#run: () -> Array[String]
```

- `Backup#run`: Pushes the copies, never forced, and returns the names of their branches on the remote.

### Backup::Copies

```rbs
Backup::Copies#outgoing_lines: () -> Array[[String, String]]
Backup::Copies#learn_published: () -> bool
Backup::Copies#push: () -> Array[String]
```

- `Backup::Copies#outgoing_lines`: Every line that the backup would send, without what the remote has now and without the commits of the base.
- `Backup::Copies#push`: Pushes every branch, never forced, and returns their names.

### Backup::Files

```rbs
Backup::Files#tree: (except: Array[String]) -> String
```

- `Backup::Files#tree`: The tree of all files as they are now, also untracked ones, without ignored ones and without the folders of `except`.

### Backup::Worktree

```rbs
Backup::Worktree#name: () -> String
```

- `Backup::Worktree#name`: The name of its folder, as a part of a branch name.

### Branch

```rbs
Branch#change_id: () -> String?
Branch#staged_change_id: () -> String?
Branch#outgoing_lines: () -> Array[[String, String]]
Branch#learn_published: () -> bool
Branch#push: () -> String
```

- `Branch#change_id`: The ID of what the commits of the branch change since the base: the same after a new commit message, a rebase or a merge of the base that leaves the changed lines and their surroundings alone.
- `Branch#staged_change_id`: The ID that change_id gives after a commit of the staged changes.
- `Branch#outgoing_lines`: Every line of the commits that a push would send, with its place, without the commits of the base, which counts as published.
- `Branch#push`: Pushes the commit, never forced, and returns its ID, which the remote then has.

### Buffer

```rbs
Buffer#content: () -> String
Buffer#replace: (String | Regexp anchor, ?String? replacement, ?count: Integer) ?{ (MatchData) -> _ToS } -> String
Buffer#replace_line: (String line, String replacement, ?count: Integer) -> String
Buffer#insert_before_line: (String line, String addition, ?count: Integer) -> String
Buffer#insert_after_line: (String line, String addition, ?count: Integer) -> String
Buffer#insert_after: (String | Regexp anchor, String addition, ?count: Integer) -> String
Buffer#insert_before: (String | Regexp anchor, String addition, ?count: Integer) -> String
Buffer#delete: (String | Regexp anchor, ?count: Integer) -> String
```

- `Buffer#content`: The text with the newlines of the file.
- `Buffer#replace`: Replaces each match of anchor (String or Regexp) with replacement, used literally, or with the block's result; the block gets the MatchData.
- `Buffer#replace_line`: Replaces each whole line whose text, without leading and trailing blanks, equals line.
- `Buffer#insert_before_line`: Inserts addition as whole lines before each line that matches as in replace_line, with that line's indentation.
- `Buffer#insert_after_line`: Inserts addition as whole lines after each line that matches as in replace_line, with that line's indentation.

### Busy

```rbs
Busy.retry: [T] () { () -> T } -> T
```

### Cli

```rbs
Cli.run: (Array[String] argv, ?err: _Output) -> Integer
Cli.takes?: (Array[String] names, Integer count) -> bool
```

- `Cli.run`: Runs one subcommand and returns its exit status; a wrong call prints the usage and returns 2, and a refused one prints its reason on one line and returns 1.
- `Cli.takes?`: Whether a command with these argument names can be called with so many; a last one in brackets can be left out or repeated.

### Command

```rbs
Command.capture: (*String command, ?chdir: String, ?input: String, ?env: Hash[String, String]) -> String
Command.bytes: (*String command, ?chdir: String, ?input: String, ?env: Hash[String, String]) -> String
Command.each_part: (*String command, separator: String, ?chdir: String, ?input: String) { (String part) -> void } -> void
Command.combined: (*String command) -> [String, Integer?]
```

- `Command.capture`: The standard output of `command`, read as bytes, in UTF-8, with CRLF turned into LF; `input` goes to its standard input, and `env` adds variables to its environment.
- `Command.bytes`: The standard output of `command` as it is, in binary: for output that can hold any encoding.
- `Command.each_part`: Yields the standard output of `command` in parts, each up to `separator` and without it, in binary, while `input` goes as it is to its standard input from another thread, so that neither side waits for the other: for output too large to hold at once.
- `Command.combined`: The standard output and error output of `command` in one text, in the order it printed them, in UTF-8 and LF, and its exit status: for programs whose failure is a result.

### Commit

```rbs
Commit.rules_from: (String path) -> Array[Symbol]
Commit.read: (String path, ?folder: String) -> Commit
Commit#subject: () -> String
Commit#findings: (?Array[Symbol] rules) -> Array[Words::Finding]
```

- `Commit.rules_from`: The rules named under `commit: rules:` in a settings file, or DEFAULT_RULES without one.
- `Commit.read`: Reads a message file, with the settings that apply to `folder`: git runs its hooks in the work tree, while the message can be in another folder.
- `Commit#findings`: The findings of the rules, as Words::Finding.

### Config

```rbs
Config.for: (String path, String name) -> Hash[String, untyped]
Config.section: (String path, String name) -> Hash[String, untyped]
Config.choice: (Array[untyped] names, Array[untyped] known, String what, ?String place) -> Array[Symbol]
```

- `Config.for`: The settings under `name` that apply to a file or folder; empty without a settings file.
- `Config.section`: The settings under `name` in one settings file; empty when the file or the section does not exist.
- `Config.choice`: The names as symbols; raises ArgumentError for one that is not known, and lists the known ones.

### Diff

```rbs
Diff.lines: (String before, String after) -> Array[Change]
```

- `Diff.lines`: The changes that turn before into after, in order; empty when the texts are equal byte for byte.

### Diff::Change

```rbs
Diff::Change#to_s: () -> String
```

### Difference

```rbs
Difference#id: () -> String?
```

- `Difference#id`: The ID, or nil when nothing changes.

### Dotnet

```rbs
Dotnet.build: (String project, log: String, ?configuration: String, ?command: Array[String]) -> Result
Dotnet.test: (String project, filter: String, trx: String, log: String, ?configuration: String, ?command: Array[String]) -> Result
```

- `Dotnet.build`: Builds the project, in Release unless the call names a configuration, and saves the log; a failed build is a Result, not an exception.
- `Dotnet.test`: Runs the built tests of the project that match the filter, with a trx logger, and saves the log.

### Dotnet::Result

```rbs
Dotnet::Result#success?: () -> bool
```

### Draft

```rbs
Draft.read: (String path, ?rules: Array[Symbol]) -> Draft
Draft.rules_for: (String path) -> Array[Symbol]
Draft#findings: () -> Array[Words::Finding]
Draft#clean!: () -> self
Draft#fill: (String placeholder, String value, ?count: Integer) -> Draft
Draft#stored_as?: (String? posted) -> bool
```

- `Draft.rules_for`: The Words rules that `draft: rules:` in `.claude_rb.yml` names for the file, or all of them.
- `Draft#clean!`: Returns self when the draft has no finding; raises Error with every finding otherwise.
- `Draft#fill`: A new draft with each placeholder replaced by value, used literally.
- `Draft#stored_as?`: Whether GitHub stored this draft: the same bytes, apart from one trailing "\n" (chomp would also hide a CR).

### Draft::Post

```rbs
Draft::Post.read: (String path, ?rules: Array[Symbol]) -> Post
```

- `Draft::Post.read`: Reads a file whose first line is the title (a leading "# " or "Title: " is dropped) and whose next non-blank line starts the body.

### FileLock

```rbs
FileLock.hold: [T] (Array[String] paths) { () -> T } -> T
```

- `FileLock.hold`: Waits for every file, yields, and returns the block's value.

### Gh

```rbs
Gh#run: (*String args, ?input: String?) -> String
Gh#json: (*String args, ?input: String?) -> untyped
```

- `Gh#run`: Runs gh and returns its standard output; `input` goes to its standard input with LF newlines.
- `Gh#json`: Runs gh and parses its output.

### Incoming

```rbs
Incoming#allow?: (String mode, String path) -> bool
Incoming#to_s: () -> String
```

- `Incoming#allow?`: Whether a change that leaves this mode at this path may come in.

### Issue

```rbs
Issue.file: (String repo, Draft::Post post, ?labels: Array[String], ?gh: Gh) -> Filed
Issue.comment: (String repo, Integer number, Draft draft, ?gh: Gh) -> Comment
Issue.search: (String repo, Array[String] terms, ?gh: Gh) -> Array[Found]
Issue.unfiled: (String repo, Array[Draft::Post] posts, author: String, ?gh: Gh) -> Array[Draft::Post]
```

- `Issue.file`: Creates the issue, reads its body back, then adds each label.
- `Issue.comment`: Posts a clean draft as a comment on an issue or pull request, then reads the stored body from the reply.
- `Issue.search`: Lists the issues, open and closed, that match any of the search terms, each once, by number.
- `Issue.unfiled`: Returns the posts whose title matches no issue that the author filed, open or closed.

### Lf

```rbs
Lf.lf: (_ToS) -> String
```

### Mutant

```rbs
Mutant.run: [T] (Array[Change] changes) { () -> T } -> T
```

- `Mutant.run`: Applies every change in one all-or-nothing edit, yields, and returns the block's value.

### Originals

```rbs
Originals#same?: (String path) -> bool
Originals#restore: () { (Array[String] paths) -> Array[String] } -> Array[String]
```

- `Originals#same?`: Whether the folder has at the path what was copied: nothing, a folder, or a file of the same kind, mode and content.
- `Originals#restore`: Puts back everything that has changed since, and returns the paths to look at: of files that were moved away, and of those that cannot be put back.

### PR

```rbs
PR.open: (String repo, base: String, head: String, post: Draft::Post, ?gh: Gh) -> PR
PR.search: (author: String, created: Date, ?gh: Gh) -> Array[Found]
PR#body: () -> String
PR#preview: (Draft draft) -> Preview
PR#update: (Draft draft) -> String
PR#threads: () -> Array[Thread]
PR#reply: (Thread thread, Draft draft) -> String
PR#resolve: (Thread thread) -> String
```

- `PR.open`: Opens a pull request from head into base with a clean post, reads the body back, and returns the PR.
- `PR.search`: The pull requests that `author` created on the UTC day `created` (a Date), oldest first.
- `PR#preview`: The full new text, and the lines it removes from and adds to the live body.
- `PR#update`: Sends a clean draft as the body, reads the body back, and raises Gh::Error if it differs.

### Path

```rbs
Path.from: (_ToS) -> String
Path.target: (String path) -> String
Path.bytes: (String path) -> String?
Path.entry: (String root, String path) -> File::Stat?
Path.file?: (String root, String path) -> bool
Path.identity: (String path) -> String
Path.same?: (String path, String other) -> bool
```

- `Path.target`: The file that a path names, through every link and by its full name; the path itself when there is no such file.
- `Path.bytes`: The bytes of the file, or nil when there is no such file.
- `Path.entry`: What a folder has at a path inside it, also a link to nothing; nil when nothing is there, or only behind a link, because that belongs to another folder.
- `Path.file?`: Whether a folder has a file, or a link to anything, at a path inside it.
- `Path.identity`: A name that every path to a file gives: the number of its folder on the disk, and its name there in lower case.
- `Path.same?`: Whether two paths name one file; two paths without a file are the same only when they are equal.

### Push

```rbs
Push#run: () -> String
Push#tag: (String name) -> String
Push#change: () -> String
```

- `Push#run`: Pushes the branch, and returns the commit ID that the remote then has.
- `Push#tag`: Pushes an annotated tag, when every check passes and a branch of the remote has its commit, and returns its ID.
- `Push#change`: The ID that a review of the committed and staged changes names; raises Error when nothing changes.

### Push::ReviewCheck

```rbs
Push::ReviewCheck#findings: (Branch | Tag outgoing) -> Array[String]
```

### ReadLog

```rbs
ReadLog.read: (String path, String bytes) -> void
ReadLog.read_part: (String path, String bytes) -> void
ReadLog.seen: (String path) -> Integer?
ReadLog.digest: (String bytes) -> Integer
```

- `ReadLog.read`: O(n) time in the size of the bytes.
- `ReadLog.read_part`: Records a read of some lines, which does not make an older read of the whole file current.
- `ReadLog.seen`: The digest of what was read of the file, through this path or another one; nil when it was not read.

### Repository

```rbs
Repository#stage: () -> Array[String]
Repository#unstage: () -> void
Repository#commit: (String message) -> void
Repository#push: () -> void
Repository#merge_upstream: (?incoming: Incoming?) -> void
Repository#unsent?: () -> bool
Repository#outgoing_lines: () -> Array[[String, String]]
Repository#learn_published: () -> bool
Repository#remote_urls: () -> Array[String]
Repository.without_credentials: (String text) -> String
```

- `Repository#stage`: Stages every change that .gitignore allows, and returns the changed paths.
- `Repository#push`: Pushes the branch to its upstream, never forced.
- `Repository#merge_upstream`: Gets what others pushed to the upstream and merges it.
- `Repository#unsent?`: Whether a commit waits to be pushed.
- `Repository#outgoing_lines`: Every line that a push of the staged changes would send, with its place: the staged lines, and those of each commit that waits, also when a later one removed them, with the messages and the names of new files.
- `Repository#learn_published`: Learns which commits others have pushed, so that outgoing_lines leaves them out.
- `Repository#remote_urls`: The addresses that a push goes to, without the user name and password that an address can hold.
- `Repository.without_credentials`: A text, such as a message, without the user names and passwords of its addresses.

### Reviews

```rbs
Reviews.missing: (String folder, String change, Array[String] reviewers, ?base: String) -> Array[String]
Reviews#check_reviewers: (Array[String] names) -> void
Reviews#save: (String change, String reviewer, String text) -> String
Reviews#missing: (String change, Array[String] reviewers) -> Array[String]
Reviews#needs: (String change, Array[String] reviewers) -> Hash[String, String]
```

- `Reviews.missing`: What a change still needs, as `missing` says it, in the folder that holds most of its reports: `folder` can be a pattern of Dir.glob, such as `items/*/reviews`.
- `Reviews#check_reviewers`: Raises Error for names that cannot each have a report of their own.
- `Reviews#save`: Keeps the report of a reviewer, in place of an earlier one for the same change, and returns its path.
- `Reviews#missing`: What a change still needs, in words: a report of each reviewer, and the answers.
- `Reviews#needs`: Each file that a change needs, with the words that say so while it is missing.

### Scripts

```rbs
Scripts.save: (String target, String text, ?root: String, ?time: Time) -> String
```

- `Scripts.save`: Writes text to a new script of the project and returns its path.

### Secrets

```rbs
Secrets.findings: (String text) -> Array[Finding]
```

- `Secrets.findings`: The findings of every rule, in line order.

### Signatures

```rbs
Signatures.scan: (String root) -> Array[Entry]
Signatures.markdown: (Array[Entry] entries) -> String
Signatures.fill: (String text, String generated) -> String
```

- `Signatures.scan`: The public methods of every file under root/lib, sorted by owner, then in source order.
- `Signatures.markdown`: Markdown with one heading, an rbs block and a summary list per owner.
- `Signatures.fill`: The text with the region between BEGIN_MARK and END_MARK replaced by the generated Markdown.

### Sync

```rbs
Sync.checks: (Array[untyped]? names, Gh gh) -> Array[_SyncCheck]
Sync#run: () -> Array[String]
```

- `Sync.checks`: The named checks, or the default ones for nil.
- `Sync#run`: Commits and pushes, and returns the committed paths.

### Sync::PrivateCheck

```rbs
Sync::PrivateCheck#findings: (Repository repository) -> Array[String]
```

### Sync::SecretCheck

```rbs
Sync::SecretCheck#findings: (Repository repository) -> Array[String]
```

- `Sync::SecretCheck#findings`: Commits of others are not sent again.

### Tag

```rbs
Tag#change_id: () -> nil
Tag#outgoing_lines: () -> Array[[String, String]]
Tag#push: () -> String
```

- `Tag#change_id`: A tag changes no file, so it needs no review.
- `Tag#outgoing_lines`: Every line of the tag, and of a tag that it names, with its place.
- `Tag#push`: Pushes the tag, never forced, and returns its ID.

### Text

```rbs
Text.read: (String path) -> String
Text.edit: (String path, ?check: _Check?, ?crlf: Symbol?) { (Buffer) -> void } -> void
Text.edit_all: (*String | Array[String] paths, ?check: _Check?, ?crlf: Symbol?) { (Hash[String, Buffer]) -> void } -> void
Text.create: (String path, String text) -> void
Text.write: (String path, String text, ?crlf: Symbol?) -> void
Text.lf!: (*String | Array[String] paths) -> void
Text.stdin: (?IO | StringIO input) -> String
Text.lines: (String path, Range[Integer] range) -> String
```

- `Text.read`: The text of the file.
- `Text.edit`: Yields a Buffer for one file; see edit_all.
- `Text.edit_all`: Yields {path => Buffer} for a group of files.
- `Text.create`: Creates a file; of several programs that create it at once, one succeeds.
- `Text.write`: Creates or replaces the whole file, in LF; crlf: :keep writes the newlines of the text as they are.
- `Text.stdin`: The text sent to standard input, read as bytes, in UTF-8, with CRLF turned into LF, so a heredoc can carry text into a script without a temporary file.
- `Text.lines`: Lines `range` of the file, counted from 1, with their newlines; an endless range reads to the end.

### Transaction

```rbs
Transaction.move: (String from, String to) -> void
Transaction.clean_up: (String path) -> void
Transaction#commit: () -> void
```

- `Transaction.move`: Renames a file over another one.
- `Transaction.clean_up`: Deletes a file of this class.
- `Transaction#commit`: Writes the copies, checks them, then moves every copy into place, or restores every original.

### Uml

```rbs
Uml.blocks: (String text) -> Array[String]
Uml.diagrams: (String path) -> Array[String]
Uml.run: (Array[String] paths, ?renderer: _Renderer) -> Integer
Uml.check: (Array[String] paths, ?renderer: _Renderer, ?limits: Hash[Symbol, Integer]) -> Integer
Uml.review: (String source, ?limits: Hash[Symbol, Integer]) -> Array[String]
```

- `Uml.blocks`: The diagram bodies of the ```mermaid fences in Markdown text.
- `Uml.diagrams`: A .mmd file is one diagram; any other file holds diagrams in ```mermaid fences.
- `Uml.run`: Renders every diagram of every path, and returns how many were checked.
- `Uml.check`: Renders every diagram, then reviews every class diagram.
- `Uml.review`: The findings of one diagram: labels that render as links, for every diagram, and the design review, for class diagrams.

### Uml::Diagram

```rbs
Uml::Diagram.class_diagram?: (String source) -> bool
Uml::Diagram.parse: (String source) -> Diagram
Uml::Diagram#allowed?: (Symbol rule, ?String? type) -> bool
Uml::Diagram#read: (String source) -> void
```

- `Uml::Diagram#read`: O(n) in the number of lines.

### Uml::Labels

```rbs
Uml::Labels.findings: (String source) -> Array[String]
```

- `Uml::Labels.findings`: One finding per line whose Markdown text has a link; an empty target, as in `List[T]()`, renders as text.

### Uml::Mmdc

```rbs
Uml::Mmdc.render: (String source) -> void
Uml::Mmdc.command: (?String search_path) -> String?
Uml::Mmdc.command!: () -> String
Uml::Mmdc.arguments: (String input, String output, ?String? config) -> Array[String]
Uml::Mmdc.error_text: (String output) -> String
```

- `Uml::Mmdc.command`: The first Mermaid CLI on the search path, or nil.
- `Uml::Mmdc.arguments`: The mmdc arguments; a puppeteer config file (for example one that turns off the Chrome sandbox) is passed with -p.

### Uml::Review

```rbs
Uml::Review.findings: (Diagram diagram, ?Hash[Symbol, Integer] limits) -> Array[String]
Uml::Review.cycle_findings: (Diagram diagram) -> Array[String]
Uml::Review.layer_findings: (Diagram diagram) -> Array[String]
Uml::Review.layer_ranks: (Array[Diagram::Layer] layers) -> [Hash[String, Integer], Array[String]]
Uml::Review.member_findings: (Diagram diagram, ?Integer limit) -> Array[String]
Uml::Review.dependency_findings: (Diagram diagram, ?Integer limit) -> Array[String]
Uml::Review.duplicate_findings: (Diagram diagram) -> Array[String]
```

- `Uml::Review.findings`: `limits` replaces the named LIMITS.
- `Uml::Review.layer_findings`: A type depends only on types of its own layer or of a lower one; types in no layer are not checked.
- `Uml::Review.layer_ranks`: Returns the rank of each layered type (0 is the top layer), and a finding for each type in two layers.
- `Uml::Review.dependency_findings`: Inheritance and interface realization are not counted: a type may extend and implement freely.
- `Uml::Review.duplicate_findings`: A method signature declared by types of two or more inheritance families.

### Uml::Review::Families

```rbs
Uml::Review::Families#root: (String type) -> String
```

- `Uml::Review::Families#root`: A root is a type with no parent entry.

### Uml::Review::StronglyConnected

```rbs
Uml::Review::StronglyConnected.components: (Array[String] nodes, Hash[String, Array[String]] graph) -> Array[Array[String]]
Uml::Review::StronglyConnected.visit: (String node, Hash[String, Array[String]] graph, Hash[Symbol, untyped] state) -> void
Uml::Review::StronglyConnected.close_component: (String root, Hash[Symbol, untyped] state) -> void
```

### Usage

```rbs
Usage.from_status: (String json_text) -> Usage
Usage.from_paste: (String text, ?now: Time) -> Usage
Usage#to_h: () -> Hash[String, Hash[String, untyped]?]
Usage#line: () -> String
Usage#known?: () -> bool
Usage#save: (String path, ?time: Time) -> void
```

- `Usage.from_status`: Reads the status line JSON; an absent window, an absent rate_limits object or empty input gives nil windows.
- `Usage.from_paste`: Reads the text that /usage prints, also inside a longer prompt; a block it does not hold gives a nil window.
- `Usage#line`: One status line, such as "5h 37% · 7d 12%"; an unknown share shows as "?".
- `Usage#known?`: True when at least one window is known.
- `Usage#save`: Writes the windows and the time of writing as JSON, in LF.

### Watch

```rbs
Watch#wait: (*Symbol events, timeout: Integer | String) -> Event?
```

- `Watch#wait`: Waits for the first of the named events and returns it, or nil when the timeout (seconds, or "30m", "24h") ends the wait.

### Words

```rbs
Words.findings: (String text, ?rules: Array[Symbol]) -> Array[Finding]
```

- `Words.findings`: The findings of the named rules, in line order.

### Words::Finding

```rbs
Words::Finding#to_s: () -> String
```
<!-- signatures:end -->

Requirements: Ruby 4.0 or later; the `gh` CLI for the GitHub classes; the Mermaid CLI (`npm install -g @mermaid-js/mermaid-cli`) for `Uml`.

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [MIT License](LICENSE)
