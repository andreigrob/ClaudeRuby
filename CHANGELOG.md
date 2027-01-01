# Changelog

## 0.17.0

- `claude_rb sync FOLDER INCOMING...` and `Sync.new(folder, incoming: [...])` limit what `remote: merge` takes over from others: new and changed plain files below the named folders, and deletions there. With `!NAME`, a file or folder of this name is refused there at any depth, in any letter case and with its accents as one character or as two, such as in `claude_rb sync notes inbox '!settings.json'`. Any other change, a new or changed link or submodule, and a name that a system can read as another one are refused before a file changes, and the message names up to ten of the paths. Without these arguments, everything is merged as before. `Incoming` is the class of the rule.
- `claude_rb backup` to an empty remote with another object format than the clone names the problem in one line, without the push command. `Backup.new(folder, remote).run` raises `Repository::Error` there in place of `Command::Failure`, and so does a push whose remote cannot be read after it.

## 0.16.0

- `claude_rb backup` keeps a branch that was rebased or amended after the last backup, or that is behind the one on the remote: it goes out as `rewritten/BRANCH`, beside the earlier `BRANCH`, without force. Before, the remote refused it. A branch whose copy cannot lie beside a local branch, such as one named `rewritten`, is named, and the others still go out.
- `claude_rb backup` and the push of a tag refuse a remote whose objects have another format than the clone, such as a SHA-256 remote for a SHA-1 clone, before anything is sent, and so does `claude_rb push` when its check `secrets` runs. `Repository::Error` names both formats. Before, the error showed the whole push command. An empty remote does not show its format, and is not refused.
- `claude_rb sync` commits and pushes new and changed files outside the definition of a sparse checkout. Before, a new file there stopped it with the error of `git add`, and a changed one was left out without a message, so the next run can send earlier changes. A file that is absent there stays in the repository; delete it with `git rm --sparse FILE`. A sparse checkout needs Git 2.34.
- `claude_rb sync` takes back a stopped merge with one Git process for all changed files, and one more for links, instead of one for each file. A path that starts with a blank or a tab takes a process of its own, and after a filter that fails, a new process reads the rest.
- The check `private` refuses an `https://` address with a second `@`, such as `https://NAME@example.com@github.com/o/r`, because Git ends the user part at the first one. Write an `@` in a user name or password as `%40`.
- Errors and `Repository#remote_urls` no longer show the password of a web address whose user name holds an unencoded `/`, or whose password starts with digits and a `/`. The text up to the last `@` is hidden, and `***@` stands for it where what follows may not be the host that Git uses, also for an `@` in the path: `https://host/o/r@v1` is shown as `https://***@v1`. `Repository.without_credentials(text)` does this for any text.
- `Issue.search`, `Issue.unfiled` and `PR.search` read GitHub over the REST API, so they also work where the GraphQL API is refused. The results keep their fields and values. `Issue.unfiled` reads all issues of the author, not only the first 1000; the searches still read the first 100 results, `Issue.search` for each term. `Issue.search` and `Issue.unfiled` now take the repository only as `OWNER/REPO`: name another host with the variable `GH_HOST` of `gh`, not as `HOST/OWNER/REPO`.
- `Originals#restore` gives its block all changed paths in one list, and the block returns those that the stopped change wrote. Before, the block got one path and returned true or false. Change `restore { |path| written?(path) }` to `restore { |paths| paths.select { |path| written?(path) } }`.
- `Command.each_part` yields the output of a program in parts while its input goes in, for output that is too large to hold at once.

## 0.15.2

- `Uml.check`, `Uml.run` and `Uml.blocks` also read Mermaid fences that are indented, as under a list item, and remove the indentation of the fence from the diagram. Before, such a diagram was skipped without a message, so a file whose diagrams pass can now have a finding.

## 0.15.1

- The check `private` asks GitHub over the REST API, so it also works where the GraphQL API is refused, such as in a sandbox. It names the host of the address, and refuses an address that is not one of a GitHub repository, such as a folder, an `http://` address, or another port of `https://` than 443.
- The check `private` no longer takes the end of an address such as `https://example.com?@github.com/o/r`, which Git sends to example.com, for its host. Such an address is refused, and so is a password with a special character that is not percent-encoded.
- `Gh#json` raises `Gh::Error` for an answer that is not JSON.

## 0.15.0

- `claude_rb sync` merges what others pushed, with the setting `sync: remote: merge` or `Sync.new(folder, remote: :merge)`, so several computers can share a folder. A run without a change gets their commits too. The merge is tried first without changing a file: a conflict, an ignored file where others added one, or a submodule that others moved is named, and the change stays committed and unpushed. It needs Git 2.38. The default, `refuse`, fails the push as before.
- Two runs of `claude_rb sync` in one folder wait for each other, for at most `text: lock_timeout` seconds.
- `claude_rb backup FOLDER REMOTE` and `Backup.new(folder, remote).run` push every local branch, the own commits of detached worktrees, and the uncommitted changes of every worktree to a remote, never forced, when the checks of `sync:` pass. The clone stays as it is. The commits of `push: base:` count as published. It needs Git 2.36.
- `push: review_folder` can be a pattern of `Dir.glob`, for reports that lie in several folders. An existing folder is taken by its name, as before.
- `Command.capture` and `Command.bytes` take `env:`, variables for the program, and `Command::Failure#output` is what a failed program printed.
- A thread that reads a file no longer fails while another one writes a file of the same name ("can't add a new key into hash during iteration").

## 0.14.0

- `claude_rb push FOLDER` and `Push.new(folder).run` push the commits of a branch to the branch of the same name, never forced, and compare the commit ID on the remote with the one sent. `push:` in `.claude_rb.yml` sets the base, a branch of a remote, and the checks; the default check is `secrets`.
- The check `reviews` refuses a push until each of `push: reviewers` has a report on the change in `push: review_folder`, and the reports have answers. `Reviews` keeps the reports.
- `claude_rb change FOLDER` prints the ID of what a branch and its staged changes change since the base. The ID stays the same after a commit, another commit message, or a merge of the base that leaves the changed lines and the lines around them alone.
- `Push#tag(name)` pushes an annotated tag, when every check passes and a branch of the remote has its commit. It needs no checked-out branch.
- The check `secrets` also reads what a merge commit adds by itself, the messages and headers of the commits, the names of new files, files that Git treats as binary, and text with two bytes per character, for `claude_rb sync` too. It reads a renamed file only where the text changes, and all waiting commits with one Git process.
- `claude_rb sync` checks the first commit of a repository also with `log.showRoot=false`, reads the original of a replaced object, as the push sends it, accepts a tag with the name of the branch, sends no tag and no submodule that the settings `push.followTags` and `push.recurseSubmodules` of Git add, and leaves the user name and password of an address out of its errors.

## 0.13.0

- Programs that edit the same file at the same time no longer overwrite each other. `Text.edit`, `Text.edit_all`, `Text.create` and `Text.write` hold a lock for each file from the read to the replace, and wait for each other for at most `text: lock_timeout` seconds (default 30), then raise `EditError`.
- An edit raises `EditError` and changes no file when a program that does not use the lock has changed one of its files since the read.
- `Text.write` raises `EditError` when the process read the file with `Text.read` or `Text.lines` and it has changed since, also by an edit of the process itself. A file that the process did not read is replaced as before.
- `Text.write(path, text, crlf: :keep)` writes the newlines of the text as they are.
- `Mutant.run` keeps a change that another program makes during the block, restores the other files, and raises `EditError` that names the changed file, where the mutant can still be.
- One rename puts a new text in place, so a reader does not find the file missing. On Windows, a read or a replace that meets an open file is tried again for a second; a file that a program still holds open is then replaced as before, when that program lets others rename it.
- An interrupted edit of a group changes every file or none, and an original that cannot be put back is named with the place of its copy.
- Depends on digest 3.3.

## 0.12.0

- `.claude_rb.yml` sets more defaults: `commit: types` and `commit: subject_limit`, `draft: rules`, `text: crlf`, and `uml: members` and `uml: dependencies`. Every default stays as it was, and an argument of a call wins over the file.
- `Text.edit(path, crlf: :keep)`, or `text: crlf: keep`, edits a CRLF file and keeps its newlines. A file that mixes newlines is refused.
- The nearest `.claude_rb.yml` counts, from the folder of the file upwards. Before, `commit-msg` and `sync` read only the file in their own folder. A section, setting or value that does not exist raises `ArgumentError` with the valid ones.
- `claude_rb script` saves under `scripts/` in the current folder when `CLAUDE_RB_SCRIPTS` is not set, instead of refusing.
- `Watch` uses the GitHub host in `GH_HOST`, as `gh` does.
- `Command.combined` returns the output and error output of a program in one text, with its exit status. `Command::Missing` is raised for a program that is not installed, also by `Dotnet`, instead of `Errno::ENOENT`; `Command::Failure` has the exit status.
- `claude_rb` reports a file error, such as a missing file, on one line instead of a backtrace.
- `Text.edit`, `Text.write` and `Mutant.run` keep the mode of a file, so an executable script stays executable, and change the file behind a symbolic link instead of replacing the link.
- The `private` check of `claude_rb sync` names an address without its user name and password.
- `commit-msg` accepts the subjects that Git writes, such as `Merge branch` and `fixup!`, and skips the diff of `git commit --verbose`.
- `Dotnet.build` and `Dotnet.test` take `configuration:`; the default stays `Release`.

## 0.11.0

- `claude_rb sync FOLDER` and `Sync.new(folder).run` commit what changed in a Git repository and push it to the upstream of its branch, never forced. A commit that could not be pushed goes out with the next run.
- `sync:` in `.claude_rb.yml` sets the commit message and the checks: `secrets` (the default) refuses outgoing text shaped like a secret, and `private` refuses a GitHub repository that is not private.
- `Secrets.findings(text)` finds tokens, private keys and literal passwords by shape, and names the rule and the line, never the value.
- `Command.capture` takes `input:`, the text for the program's standard input; without it, the program reads an empty input instead of the caller's. `Command.bytes` returns output of any encoding, and `Command::Failure` holds the program's reason.
- A program that is not installed raises `Command::Error` or `Gh::Error` with a way to fix it, instead of `Errno::ENOENT`.
- An empty `.claude_rb.yml` gives the default commit rules instead of raising `NoMethodError`, and one that is not valid YAML raises `ArgumentError` with its path.
- `claude_rb` prints a refusal on one line, also when the message has several.

## 0.10.0

- Every method, attribute and constant in `lib/` has its RBS type in an inline comment (`#: (String path) -> String`), and `sig/claude_rb.rbs` declares the `Data` classes and the interfaces `_Check`, `_Renamer`, `_Renderer` and `_Output`. The gem ships `sig/`.
- `rake typecheck` runs Steep over `lib/`, CI runs it on every push, and `rake` runs the tests and the type check.
- `Signatures.scan(root)` reads the public methods and their inline signatures from `lib/`, and `Signatures.markdown(entries)` writes them as Markdown. `rake docs` regenerates the API reference in `README.md` and `CLAUDE_README.md` between `<!-- signatures:begin -->` and `<!-- signatures:end -->`, and a test fails when the reference is not current.
- `Dotnet::Result#success?` compares the exit status with `== 0` instead of `.zero?`, so a result without a status (`nil`) is unsuccessful instead of raising `NoMethodError`.
- `Text`'s methods are declared with `def self.` instead of `class << self`, which inline RBS does not read; the behavior is unchanged.
- `Issue.search(repo, terms)` lists the issues, open and closed, that match any of the terms, each once, by number; `Issue.unfiled(repo, posts, author:)` returns the drafts whose title matches no issue the author filed.

## 0.9.0

- `Usage.from_paste(text, now:)` reads the shares and resets that `/usage` prints, also inside a longer prompt, so a prompt hook can save them; a text without them gives nil windows.
- Depends on date 3.7, fileutils 1.8.2, json 3.3, psych 5.5, time 0.5 and tmpdir 0.3.2 instead of Ruby's default copies.

## 0.8.1

- The `attribution` rule also finds the trailers `Assisted-By`, `Generated-By` and `AI-Assisted`, an indented trailer, a line such as `Made with Claude` or `Written using Claude Code`, and the address `noreply@anthropic.com`. `Signed-off-by` stays allowed.

## 0.8.0

- `PR.search(author:, created:)` lists the pull requests an author created on one UTC day, oldest first, as `PR::Found` items.
- `Dotnet.build(project, log:)` and `Dotnet.test(project, filter:, trx:, log:)` run Release builds and filtered test runs, save the whole output as LF text, and return a `Dotnet::Result` (`status`, `summary`, `log`, `success?`).
- `Mutant.run(changes) { ... }` applies `Mutant::Change` items (`path`, `from`, `to`) in one all-or-nothing edit for the length of a block, and restores every file's original bytes afterwards, also when the block raises.

## 0.7.1

- `Usage#save(path)` writes nothing when no window is known, so a status line script run without Claude Code's input keeps the shares saved last. `Usage#known?` tells whether at least one window is known.

## 0.7.0

- `Usage.from_status(json_text)` reads the 5-hour and weekly rate limits from the JSON that Claude Code sends to a status line command; `#line` gives one status line (`5h 37% · 7d 12%`), and `#save(path)` writes the windows and the time of writing as JSON.
- `PR#number` and `PR#repo` return the pull request's number and repository, so the result of `PR.open` names the pull request it created.

## 0.6.0

- `Issue.comment(repo, number, draft)` posts a clean draft as a comment on an issue or a pull request, compares the stored body with the draft byte for byte, and returns `Issue::Comment` (`id`, `url`). A draft with findings raises `Draft::Error` and sends nothing.
- The `placeholder` rule of `Words` also finds a named placeholder such as `{{results}}` in prose, so a draft that still waits for a value cannot be sent. Code spans and fenced blocks are not checked.
- `Text.edit_all(*paths, check:)` edits a group of files as one transaction: each changed text goes to a copy next to its file, the `check:` callable gets `{path => copy}`, and only when every copy passes are the originals backed up and the copies renamed into place. A failed change, check or rename leaves every file of the group as it was. `Text.edit(path, check:)` is the same with one file, and `Text.write` writes through a copy too.
- `Gh#json` passes `input:` to `gh`, as `Gh#run` does.
- `Uml` finds the Mermaid CLI as `mmdc.cmd` or `mmdc.exe` on Windows, passes the puppeteer config named by `CLAUDE_RB_MMDC_PUPPETEER_CONFIG` with `-p`, and raises `RenderError` with the install command when the CLI is missing. The tests that need the CLI no longer skip, and CI installs it on both platforms.

## 0.5.1

- A refused `claude_rb` call (a malformed target, a missing `CLAUDE_RB_SCRIPTS`, an existing file) prints its reason on one line, `claude_rb script: <reason>`, and exits with status 1, without a Ruby backtrace. Other errors keep their backtrace.

## 0.5.0

- `claude_rb script PROJECT/PURPOSE` saves standard input as a new script, `$CLAUDE_RB_SCRIPTS/PROJECT/YYYYMMDD-HHMMSS-PURPOSE.rb`, and prints its path, so every script that runs is kept, in order. It refuses an existing name, a purpose that is not kebab case, a project name that leaves the folder (`.` or `..`), and the shared folder `lib`, whose scripts are named by purpose.
- The guide runs Ruby only from saved scripts: its examples are `claude_rb script` blocks, and it no longer shows `ruby -e`.
- The guide explains the quoting traps of `%q(...)` delimiters, `<<~` anchors in indented code and `/m` patterns, with a tested example.

## 0.4.0

- `claude_rb create PATH` and `claude_rb write PATH` write standard input to a file in LF, so a heredoc becomes a file without a shell redirect. The subcommands, `commit-msg` included, are rows of one table, `Cli::COMMANDS`, which also writes the usage.
- `Text.stdin` reads standard input as UTF-8 text in LF; `/dev/stdin` cannot be read on Windows.
- `Text.lines(path, range)` returns a range of lines, counted from 1, and raises when the range is outside the file.
- `Buffer#insert_before_line` and `#insert_after_line` insert whole lines next to a line matched as in `replace_line`, with that line's indentation.
- `Command.capture(*command)` returns a program's standard output as LF text, and raises `Command::Error` with the exit status and the error output when the program fails.
- `Diff.lines(before, after)` lists the lines that differ between two texts, from the longest common subsequence; it is empty when the texts are equal byte for byte.

## 0.3.0

- `Watch#wait(*events, timeout:)` waits for the next pull request event with `gh event listen` instead of polling: a review, a state change, a push to the head, a merge conflict or a completed check suite. It returns the event, with the API URL of what changed and a check suite's conclusion, or nil when the timeout ends the wait.
- `Gh::Error#status` gives gh's exit status.

## 0.2.1

- `Uml.check` and `Uml.review` report a diagram label that Mermaid 13 renders as a Markdown link: `[text](target)` in a state-diagram label or a flowchart Markdown string. Each finding names the fix, `#91;` and `#93;` for the brackets. The check reads the source, so it does not depend on the Mermaid version the CLI bundles.

## 0.2.0

GitHub text is LF from the draft to GitHub, and every send is checked. A pull request body that was built with Ruby's standard output on Windows had reached GitHub with CRLF.

- `Draft` stores LF, whatever the newlines of its source.
- `Draft::Post.read(path)` reads a title (a leading `# ` or `Title: ` dropped) and a body from one file.
- `Draft#fill(placeholder, value, count:)` replaces a placeholder literally, and raises unless it occurs exactly `count` times.
- `PR.open(repo, base:, head:, post:)` opens a pull request and reads its body back.
- `Issue.file(repo, post, labels:)` takes a `Draft::Post` (breaking: the title is no longer a separate argument) and reads the body back.
- `Draft#stored_as?` compares the stored text byte for byte, apart from one trailing `\n`; `chomp` had also hidden a final CR.
- `Gh` sends its input with LF, and takes the command as an argument, for tests.
- `CLAUDE_README.md`: Ruby's standard output writes CRLF on Windows; check line endings by reading bytes in Ruby.

## 0.1.1

- `Buffer` refuses an anchor that is not a String or Regexp, such as the `nil` that `text[/pattern/]` returns when nothing matches. It raises `ArgumentError` with the file name, instead of a `TypeError` from inside `String#scan`.

## 0.1.0

First release.

- `ClaudeRuby::Text` and `Buffer`: file edits with exact anchors, literal replacements, LF only, and all changes written at once or not at all.
- `ClaudeRuby::Uml`: renders Mermaid diagrams with the Mermaid CLI, and reviews class diagrams for dependency cycles, dependencies on a higher layer, methods declared by unrelated types, and size limits.
- `ClaudeRuby::Words` and `Commit`: text rules (first person, attribution lines, placeholders) and commit-message rules, with the `claude_rb commit-msg` git hook.
- `ClaudeRuby::Draft`, `PR`, `Issue` and `Gh`: GitHub drafts that are checked before `gh` sends them, pull request body updates that are read back, and review threads.
- `CLAUDE_README.md`: the guide for agents, tested against the code.
