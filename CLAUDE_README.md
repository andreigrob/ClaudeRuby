# ClaudeRuby guide

The guide for writing Ruby scripts and editing files with the `claude_rb` gem (module `ClaudeRuby`). Load it with `require "claude_rb"` or `ruby -rclaude_rb`, once the gem is installed (`gem install claude_rb`) and on the gem path. The install brings its runtime dependencies (date, digest, fileutils, json, psych, time and tmpdir) at the versions the gem is tested with.

## Using Ruby

Ruby 4.0 is the language for scripts, data processing and file edits. `test/claude_readme_test.rb` runs every `ruby` block in this section.

### Running scripts from Git Bash

- Run Ruby from a script file, never with `ruby -e`, even for one edit. `claude_rb script PROJECT/PURPOSE` saves standard input as `$CLAUDE_RB_SCRIPTS/PROJECT/YYYYMMDD-HHMMSS-PURPOSE.rb` and prints the path, so every script that ran is kept, in the order it ran. Without the variable, scripts go to `scripts/` in the current folder. Feed it a quoted heredoc: the quotes in `<<'RUBY'` stop bash from expanding `$`, backticks and backslashes. Then run the file, and run it again from the same file when it is needed again.
- Keep scripts that serve several projects in `$CLAUDE_RB_SCRIPTS/lib`, named by purpose (`swap-text.rb`) and created with `claude_rb create`. They take every path and value from `ARGV`, and start with a comment that states what they do and their arguments. Look there before writing a new script.
- Process all text through the gem. Never write a file with a shell redirect, `tee`, `sed -i` or a patch file: `claude_rb create` and `claude_rb write` write standard input to a file, `Text.stdin` reads it in a script, `Text.lines` reads a range of lines, `Command.capture` returns a program's output, and `Diff.lines` compares two texts.
- Pass paths and values as arguments (`ARGV`). Do not paste them into the code.
- `ClaudeRuby::Text` accepts Git Bash paths (`/c/work/...`). Other Ruby code needs `C:/...` paths: use `cygpath -m` in bash, or `ClaudeRuby::Path.from` in Ruby.
- On Windows, Ruby's standard output is in text mode: `print`, `puts` and `$stdout.write` turn each `\n` into `\r\n`. Never build a file or a request body from Ruby's output through a pipe or a redirect. Write files with `ClaudeRuby::Text.write`, and pass text to other programs through `ClaudeRuby::Gh` or `Open3` (`stdin_data:` is binary). Where standard output must carry file content, call `$stdout.binmode` first.
- Check line endings by reading bytes in Ruby (`File.binread(path).count("\r")`, or `JSON.parse(gh_output)` with the input in binary mode), not with `grep`, `tr` or `cat -A` on shell pipes, whose own conversions can hide CR.
- Print only what the next step reads. Let errors end the script as exceptions, so the exit status is nonzero and the message says what went wrong.

```sh
script=$(claude_rb script demo/rename <<'RUBY'
require "claude_rb"

path, old_name, new_name = ARGV
ClaudeRuby::Text.edit(path) { |file| file.replace(old_name, new_name, count: 2) }
RUBY
)
ruby "$script" src/app.rb OldName NewName
```

### Anchors, quotes and indentation

- For an indented line, use `replace_line`. It matches the whole line whatever its indentation, and indents each line of the replacement like the matched line, so no spaces are counted by hand:

```ruby
require "claude_rb"

ClaudeRuby::Text.edit("rules.md") do |file|
  file.replace_line("- build objects with constructors.", <<~TEXT)
    - build objects with constructors;
    - use a factory function when it implements a design pattern.
  TEXT
end
print ClaudeRuby::Text.read("rules.md")
```

- For other edits, copy the anchor from `grep -n` output, or from `cat -A` when blanks matter. Do not write an anchor from memory: one wrong space makes it miss.
- `<<~` removes the common indentation of a heredoc. Text that must start indented goes through `replace_line`, or gets its indent written into a plain string.
- `'\n'` is a backslash and an `n`. `"\n"` and heredocs give a newline. Write an anchor that contains the two characters `\n` of source code with `'...'` or `%q{...}`.
- A quoted heredoc (`<<~'TEXT'`) keeps `#{}` and backslashes literal. An unquoted one interpolates.
- `%q(...)` and `%(...)` treat their delimiters as special: `\(` and `\)` lose the backslash, and an unbalanced `(` in the text ends the string early or never. Use a delimiter that the text does not contain (`%q{...}`, `%q[...]`, `%q|...|`) or a quoted heredoc. Regex source (`\(`, `\$`) and fragments of calls are the usual cases:

```ruby
puts %q(a\(b\)) # the delimiters lose their backslash: a(b)
puts %q{a\(b\)} # other delimiters keep it: a\(b\)
```

- `<<~` also strips the indentation an anchor needs: a line 4 spaces deep in a class body loses its spaces, and the anchor misses. Match indented code with `replace_line`, or with a Regexp anchor such as `/def name\n.*?\n  end\n/m`, which counts no spaces.
- With `/m`, `.` also matches newlines, so `(.*)$` runs to the end of the text. Write `[^\n]*` for the rest of a line.
- Do not edit a script with another script: the heredocs and quotes nest twice. Write a new script instead.
- When the library refuses an anchor, nothing was written. Read the reported count, look at the lines with `grep -n`, fix the anchor or `count:`, and run the script again. Do not shorten the anchor until it matches somewhere else.

### Script style

The clean-code rules apply to scripts too:
- Write small methods with names that state their intent. Put fixed data in constants.
- Raise `ClaudeRuby::EditError` or `ArgumentError` with what went wrong and how to fix it. Use `abort` only at the top level of a script.
- Do not use flag arguments. Use keyword arguments for options.
- Ruby 4.0 moved some former default gems, such as `csv`, to bundled gems. On a `LoadError`, run `gem install <name>`.
- Test shared code with minitest: one concept per test, `Dir.mktmpdir` for files, and a mutant run that proves each new check fails without the code it tests.
- After edits, run `ClaudeRuby::Text.lf!(paths)`, `git diff --stat` and `git ls-files --eol`.

```ruby
require "claude_rb"

# Raises the patch number of every release heading in a changelog.
RELEASE_HEADING = /^## (\d+)\.(\d+)\.(\d+)$/

def next_patch(match)
  major, minor, patch = match.captures.map(&:to_i)
  "## #{major}.#{minor}.#{patch + 1}"
end

ClaudeRuby::Text.edit("CHANGELOG.md") do |file|
  file.replace(RELEASE_HEADING, count: 2) { |match| next_patch(match) }
end
```

### Data processing

Use the standard library: `json` and `yaml` are default gems, and `csv` is an installed bundled gem. Read and write through `ClaudeRuby::Text`, so the bytes and newlines stay right.

```ruby
require "json"
require "claude_rb"

data = JSON.parse(ClaudeRuby::Text.read("data.json"))
data["items"].each { |item| item["size"] *= 2 }
ClaudeRuby::Text.write("data.json", JSON.pretty_generate(data) + "\n")
```

```ruby
require "yaml"
require "claude_rb"

config = YAML.safe_load(ClaudeRuby::Text.read("config.yml"))
puts config.fetch("name")
```

```ruby
require "csv"
require "claude_rb"

rows = CSV.parse(ClaudeRuby::Text.read("table.csv"), headers: true)
puts rows.sum { |row| row["count"].to_i }
```

For the JSON output of `gh`, ask for the fields with `--json`, and read them with `Gh#json`:

```sh
script=$(claude_rb script demo/list-pull-requests <<'RUBY'
require "claude_rb"

pulls = ClaudeRuby::Gh.new.json("pr", "list", "--repo", ARGV[0], "--json", "number,title")
pulls.each { |pull| puts "#{pull["number"]} #{pull["title"]}" }
RUBY
)
ruby "$script" OWNER/REPO
```

Read a large file one line at a time, and do not load it whole. A session transcript (`.jsonl`, tens of MB) has one JSON value per line:

```ruby
require "json"

tool_calls = 0
File.foreach("events.jsonl", chomp: true) do |line|
  tool_calls += 1 if JSON.parse(line)["type"] == "tool_use"
end
puts tool_calls
```

### Program output and comparison

`Command.capture` runs a program and returns its standard output as LF text, and raises `Command::Failure` with the exit status (`status`) and the error output (`reason`) when it fails, or `Command::Missing` when it is not installed; both are a `Command::Error`. `input:` is the text for its standard input, sent in LF; without it, the input is empty. `Command.bytes` returns the output unchanged, for output that is not UTF-8 text, and `Command.combined` returns the output and error output in one text, with the exit status, for a program whose failure is a result. `Diff.lines` lists the lines that differ, from the longest common subsequence: `-` for a line only in the first text, `+` for one only in the second, with its line number. It is empty when the texts are equal byte for byte.

```ruby
require "rbconfig"
require "claude_rb"

before = ClaudeRuby::Command.capture(RbConfig.ruby, "-e", "puts %w[--help --version]")
after = ClaudeRuby::Command.capture(RbConfig.ruby, "-e", "puts %w[--help --verbose]")
puts ClaudeRuby::Diff.lines(before, after)
```

## Settings

Every feature works without setup. A `.claude_rb.yml` changes the defaults: the nearest one counts, from the folder of the file that is worked on upwards, and only that one. `claude_rb commit-msg` starts in the current folder, and `claude_rb sync` in the synced one. An argument of a call wins over the file.

```yaml
commit:
  types: [archive]
  subject_limit: 100
draft:
  rules: [placeholder]
push:
  base: origin/develop
sync:
  message: "docs: update {files}"
  remote: merge
text:
  crlf: keep
  lock_timeout: 60
uml:
  members: 10
  dependencies: 6
```

| Setting | Default | Meaning |
|---|---|---|
| `commit: rules` | `conventional`, `length`, `blank_line`, `first_person` | The rules for commit messages; see "Commit". |
| `commit: types` | none | Subject types that are allowed next to the standard ones. |
| `commit: subject_limit` | `72` | The most characters of a subject. |
| `draft: rules` | `first_person`, `attribution`, `placeholder` | The text rules for drafts that are read from a file. |
| `push: base` | none | The branch that a change is compared with; without it, the default branch of the remote. See "Push". For a backup, the branch whose commits count as published. |
| `push: checks` | `secrets` | What must pass before a push of `claude_rb push`. |
| `push: reviewers` | none | Who must have reviewed a change, for the check `reviews`. |
| `push: review_folder` | none | The folder of the reports, for the check `reviews`, or a pattern of several; it can be relative to the repository. |
| `sync: message` | `Update {files}` | The commit subject; see "Sync". |
| `sync: checks` | `secrets` | What must pass before a push; see "Sync". |
| `sync: remote` | `refuse` | When others have pushed: `refuse`, or `merge` their commits. |
| `text: crlf` | `refuse` | An edit of a CRLF file: `refuse`, or `keep` its newlines. |
| `text: lock_timeout` | `30` | The most seconds that an edit waits for another edit of the same file. |
| `uml: members` | `7` | The most public members of one type. |
| `uml: dependencies` | `4` | The most outgoing dependencies of one type. |

A section or setting that does not exist, and a value of another kind, raise `ArgumentError`, which names the file and what is valid.

## Text

`ClaudeRuby::Text` edits UTF-8 text files the safe way:
- it reads and writes bytes (`binread`, `binwrite`), so Windows text mode never adds CR;
- it turns CRLF in new text into LF. `create` and `write` write LF, also when `write` replaces a CRLF file, and `write` with `crlf: :keep` writes the newlines of the text as they are;
- every anchor must occur exactly `count:` times (default 1), or `EditError` names the file, the anchor and the count;
- an anchor is a String or a Regexp; anything else, such as the `nil` from a `text[/pattern/]` that found nothing, raises `ArgumentError` with the file name;
- replacement text is literal: `\1`, `\\` and `\&` are not expanded;
- all changes in one `edit` block are written once, at the end; if one fails, the file is unchanged;
- it writes each changed file to a copy next to it, runs the `check:` callable on the copies, and only when every copy passes does it move the copies over the originals; `Text.edit_all` does this for a group of files, so a failed change, a failed check or a failed rename changes no file of the group;
- an edit never converts the newlines of a file. It refuses to edit a file that contains CR; with the setting `text: crlf: keep`, or `crlf: :keep` in the call, a CRLF file is edited as LF text and written back in CRLF, so only the edited lines change. A file that mixes newlines is always refused;
- it keeps the mode of a file, such as an executable script, and an edit through a symbolic link changes the file that the link names;
- programs that edit the same file at the same time do not overwrite each other; see "Several programs at once";
- it accepts Git Bash paths such as `/c/work/...`.

One edit from Git Bash:

```sh
script=$(claude_rb script demo/replace-text <<'RUBY'
require "claude_rb"

ClaudeRuby::Text.edit(ARGV[0]) { |file| file.replace("old text", "new text") }
RUBY
)
ruby "$script" path/to/file
```

A new file, or a whole file replaced, from a heredoc:

```sh
claude_rb create docs/new.md <<'TEXT'
# New page
TEXT
```

Lines of a file:

```sh
script=$(claude_rb script demo/first-line <<'RUBY'
require "claude_rb"

print ClaudeRuby::Text.lines(ARGV[0], 1..1)
RUBY
)
ruby "$script" path/to/file
```

Several edits in a script:

```ruby
require "claude_rb"

ClaudeRuby::Text.edit(ARGV[0]) do |file|
  file.replace("x = 1", "x = 2", count: 3)
  file.replace(/Version (\d+)/) { |match| "Version #{match[1].to_i + 1}" }
  file.insert_after("## Usage\n", "\nNew paragraph.\n")
  file.insert_before("## License", "## Credits\n\nText.\n\n")
  file.delete("obsolete line\n")
  file.replace_line("- old item", "- new item") # whole line, keeps its indentation
  file.insert_before_line("end", "log(result)") # whole lines, with the indentation of the line
  file.insert_after_line("def run", "start")
end

ClaudeRuby::Text.edit_all("a.rb", "b.rb", check: ->(copies) { system("ruby", "-c", *copies.values) }) do |files|
  files["a.rb"].replace("old_name", "new_name")
  files["b.rb"].replace("old_name", "new_name")
end # both files change, or neither

ClaudeRuby::Text.create("docs/new.md", text)  # fails if the file exists; creates folders
ClaudeRuby::Text.write("out/report.md", text) # creates or replaces the whole file
ClaudeRuby::Text.read("src/app.rb")           # UTF-8 String, bytes as stored
ClaudeRuby::Text.lf!("a.md", "b.md")          # raises if a file contains CR
ClaudeRuby::Text.lines("src/app.rb", 10..20)  # lines 10 to 20, counted from 1; 10.. reads to the end
ClaudeRuby::Text.stdin                        # standard input as UTF-8 text in LF
```

### Several programs at once

Several scripts, sessions or agents can edit the same file. What each call does with the changes of the others:

| Call | When another program changes the file |
|---|---|
| `edit`, `edit_all` | It waits until the other edit is done, then reads the new text, so both changes are kept. |
| `create` | One program creates the file; the others get `EditError`. |
| `write` after `read` in one process | `EditError`: the new text comes from an old one. Read the file again, or use `edit`. The last `read` counts; `lines` does not make an older `read` current. The same holds after an `edit` in the process itself. |
| `write` of a file that the process did not read | The file is replaced, because the text does not depend on it. |

- Change a shared file with `edit`. `write` and `claude_rb write` cannot know that a text from outside the process is old.
- An edit locks its files from the read to the replace, so keep the block short, and do not run a build or a test in it. It waits for at most 30 seconds (the setting `text: lock_timeout`), then raises `EditError` and changes nothing. A process that ends releases its locks.
- An editor or another tool does not use the lock. When it changes a file during an edit, the edit raises `EditError`, and no file of the group changes; run the edit again. Such a tool can still overwrite a change of an edit, and a change in the very short time between the comparison and the replace is not seen.
- Give all files of one change to one `edit_all`. Edits inside each other can take the locks in different orders, and then wait for each other until the time limit.
- Do not cancel an edit with `Thread#raise` on Windows: Ruby can stop responding when it arrives during a file lock. Use the time limit instead.
- On Windows, a program can keep the file open. When it lets others rename the file, as most log viewers do, the replace takes about a second longer, and the file is missing for a moment. Otherwise the edit raises `Errno::EACCES` after about a second, and changes nothing.
- The locks are empty files in the temporary folder of the user, so they hold for the programs of one user on one computer that share this folder.

```ruby
require "json"
require "claude_rb"

data = JSON.parse(ClaudeRuby::Text.read("data.json"))
data["count"] = data["items"].size
ClaudeRuby::Text.write("data.json", JSON.pretty_generate(data) + "\n") # EditError if the file has changed since the read
```

### Without the library

Code that cannot use `ClaudeRuby::Text` (for example, a project's own scripts) follows the same rules directly:
- Write LF, never CRLF. On Windows, Ruby's text mode turns `\n` into `\r\n`, so `ruby -i`, `ruby -p`, `File.write`, `IO.write` and `File.open(path, "w")` write CRLF. Write with `File.binwrite(path, text)` or `File.open(path, "wb")`, and turn CRLF in text from other sources into LF first: `text.gsub("\r\n", "\n")`.
- Read with `File.binread(path).force_encoding("UTF-8")`. Binary mode keeps the bytes, and UTF-8 lets patterns match non-ASCII text.
- Before a replacement, check `text.scan(old).size == 1`, and stop if it is not. Replace with the block form, `text.sub(old) { new_text }`, because a replacement string expands `\1`, `\\` and `\&`.
- Keep the file's encoding, and do not add a byte order mark.
- After an edit, `git diff --stat` shows only the intended lines, and new files show `i/lf w/lf` in `git ls-files --eol`. For a file that is not tracked, `grep -c $'\r'` prints 0.

## Uml

`ClaudeRuby::Uml` proves that Mermaid diagrams render, with the Mermaid CLI (`mmdc`), and reviews class diagrams for an elegant design. A Markdown file is checked fence by fence (```` ```mermaid ````), also where a fence is indented, as under a list item, and a `.mmd` file as one diagram:

```sh
script=$(claude_rb script demo/check-diagrams <<'RUBY'
require "claude_rb"

puts "#{ClaudeRuby::Uml.check(ARGV)} diagrams pass"
RUBY
)
ruby "$script" docs/design.md diagram.mmd
```

- `check` renders every diagram, then reviews every `classDiagram`. It raises `ClaudeRuby::Uml::RenderError` for a diagram that does not render, and `ClaudeRuby::Uml::DesignError` with every design finding, by file and diagram number. `run` only renders.
- The review reads each relation as "from depends on to" (`A <|-- B`: B depends on A; `A ..> B`: A depends on B), and finds:
  - dependency cycles, over all relations (Tarjan's algorithm, O(V + E));
  - a dependency from a type in a lower layer on a type in a higher one, over all relations (O(L + E));
  - more than 7 public members (the setting `uml: members`) in one type (`-`, `#` and `~` members are not counted);
  - more than 4 outgoing dependencies (the setting `uml: dependencies`) from one type; inheritance (`<|--`) and interface realization (`<|..`) are not counted.
  - a method declared by types that share no base type (DRY): the same signature in two inheritance families, found by union-find, O(M + E α(V)); fields are not compared.
- A label that Mermaid 13 renders as a Markdown link: `[text](target)` in any label of a state diagram, or in a flowchart Markdown string (`` "`…`" ``); `List[T](size)` shows as "ListT" with a link. Class, sequence and other flowchart labels stay text. Write `[` and `]` as `#91;` and `#93;`. The check reads the source, because the Mermaid CLI bundles Mermaid 12.4.1, which does not show the link.
- The number of types is not limited: many small types are fine when they make the code more elegant.
- Layers are named in Mermaid comments, from the top layer down: `%% layer <Name>: <Type>, <Type>`. A type may depend on its own layer and on lower layers. Types in no layer are not checked, and a type in two layers is a finding.
- A limit breach is accepted when the diagram states why, in a Mermaid comment: `%% allow members <Type>: <reason>`, `%% allow dependencies <Type>: <reason>`. A duplicate method is accepted with `%% allow duplicates <method>: <reason>`. A cycle or a layer finding cannot be accepted.
- The CLI is a global npm package: `npm install -g @mermaid-js/mermaid-cli`. It is found on `PATH` as `mmdc` (`mmdc.cmd` or `mmdc.exe` on Windows); a missing CLI raises `RenderError` with that command. `CLAUDE_RB_MMDC_PUPPETEER_CONFIG` names a puppeteer config file that mmdc gets with `-p`, for example `{"args":["--no-sandbox"]}` where headless Chrome needs it.

## Commit

`ClaudeRuby::Commit` checks a commit message against the rules a repository chooses. `Words` holds the text rules that commits and GitHub drafts share: first person outside code, attribution lines (the trailers `Co-Authored-By`, `Assisted-By`, `Generated-By` and `AI-Assisted` in any case, a line that says it was generated, made, written or created with, by or using Claude, and `noreply@anthropic.com`; `Signed-off-by` is allowed), and placeholders (`#FOLLOWUP`, `TODO`, `TBD`, `XXX`, and a named one such as `{{results}}`).

```ruby
require "claude_rb"

message = ClaudeRuby::Commit.new("fix(text): keep CR out of new files\n\nThe buffer turns CRLF into LF.\n")
puts message.findings(ClaudeRuby::Commit::RULES).size
```

- The rules are `conventional` (a `type(scope)!: summary` subject, with a type of `Commit::TYPES` or of the setting `commit: types`), `length` (at most 72 characters, or `commit: subject_limit`), `blank_line` (after the subject), `first_person` and `attribution`.
- A repository names its rules in `.claude_rb.yml`; without the file, every rule except `attribution` applies:

```yaml
commit:
  rules: [conventional, length, blank_line, first_person, attribution]
```

- The subjects that Git writes (`Merge branch`, `Revert "`, `Reapply "`, `fixup!`, `squash!`, `amend!`, and `Merge pull request` of GitHub) pass `conventional` and `length`. Comment lines and the diff of `git commit --verbose` are not checked.
- As a git hook, in a repository: `printf '#!/bin/sh\nexec claude_rb commit-msg "$1"\n' > .git/hooks/commit-msg`. The hook prints each finding and stops the commit.

## Sync

`claude_rb sync FOLDER` commits every change in a Git repository and pushes it, so a folder of notes, settings or documents stays backed up. It needs `git` and a branch with an upstream, on any host:

```sh
git -C notes push -u origin main # once, to set the upstream
claude_rb sync notes
```

```ruby
require "claude_rb"

ClaudeRuby::Sync.new("notes").run # the committed paths
ClaudeRuby::Sync.new("notes", message: "Save {files}", checks: []).run
ClaudeRuby::Sync.new("notes", remote: :merge, incoming: ["inbox", "!settings.json"]).run
```

A repository chooses its settings in `.claude_rb.yml`; every setting is optional, and an argument of the call wins:

```yaml
sync:
  message: "docs: update {files}"
  checks: [secrets, private]
  remote: merge
```

| Setting | Default | Meaning |
|---|---|---|
| `message` | `Update {files}` | The commit subject. `{files}` is the path of a single changed file, or a count such as `3 files`; the paths are the body. |
| `checks` | `[secrets]` | What must pass before anything is committed or pushed; `[]` for no check. |
| `remote` | `refuse` | When others have pushed: `refuse` fails the push, and `merge` merges their commits first. |

- `secrets` refuses an outgoing line shaped like a secret, and names its place and the rule, never the value. `Secrets.findings(text)` holds the shapes: tokens of GitHub, Anthropic, AWS, Google, Slack and RubyGems, JSON web tokens, private keys, passwords in URLs, and literal password values with a digit. It reads the changed lines, also of files that Git treats as binary, what a merge commit adds by itself, the messages and headers of the commits, and the names of new files. In a renamed file it reads the lines that change, or the whole file when one commit moves and edits more than 1000 files. It cannot find a secret of another shape, one in a compressed file, one in a commit that the deprecated file `.git/info/grafts` hides, or one that a hook of Git sends by itself, such as a file of Git LFS. The push sends the branch alone: no tags and no submodules, whatever the settings of Git say. With `push.recurseSubmodules`, it is refused when a submodule commit is on no remote, as with `check`.
- `private` refuses a repository that is not private, or whose address is not one of GitHub, such as a folder, an `http://` address or another port of `https://` than 443, and names the address without a user name or password. It needs the GitHub CLI, `gh`, with a login for the host of the address, because GitHub hides a private repository from others, and asks that host over the REST API. It does not check the login: with a login for another host alone, it still asks, and trusts the answer. A special character in the user name or password of an `https://` address has to be percent-encoded, such as `%40` for an `@`. Without it, the address is named with `***@` in place of the text up to its last `@`, also one of the path, such as `https://***@v1` for `https://host/o/r@v1`, and refused.
- When a check refuses a change, or cannot answer, the change stays in the folder, unstaged. With `remote: merge`, a refusal after the merge leaves the change and the merge committed and not pushed.
- The push is never forced: when the remote has moved, it fails, and the remote keeps its commits. A commit that could not be pushed goes out with the next run. Without a change and without such a commit, nothing uses the network, unless the setting is `remote: merge`.
- In a sparse checkout, which needs Git 2.34, new and changed files outside the checked-out part are sent too. The deletion of a file there is not sent, because the file can be absent on purpose, so a renamed file stays under its old name too; delete it with `git rm --sparse FILE`, and the next run sends that. Only a file that takes the place of a folder, or a folder that takes the place of a file, removes what was there. With `remote: merge`, a new file there can go from the folder after it was sent, when commits of others are merged; the remote keeps it.
- With `remote: merge`, which needs Git 2.38, several computers can share a folder. Each run commits, merges what the others pushed, checks everything that it will send, and pushes. A run without a change gets the commits of the others too. The merge is tried first without changing a file. When it has a conflict, the change stays committed and is not pushed, and the message names the files: run `git merge`, resolve the conflict and commit. The same holds when others added a file where an ignored file of this folder is, which a merge of Git would replace, and when they changed the commit of a submodule that is checked out here, because a merge does not update its folder. The merge runs none of the hooks for merges and commits, and signs its commit when `commit.gpgSign` is set. It is refused for a changed file that is marked `assume-unchanged` or `skip-worktree`, which `git status` does not show: save its text, run `git update-index --no-assume-unchanged --no-skip-worktree FILE`, and run it again. A merge that stops, for example at a full disk, is taken back with copies of the old files. A text that nobody can explain, such as one saved in that moment, is not deleted: it moves into a folder `claude_rb-*` of the Git folder, which the message names; after an interrupt with Ctrl-C, look for it there. When the program is ended while Git changes the files, that folder still holds the old ones, and the next run commits what it finds as a change made here: look at `git status` before it.
- Two runs in one folder wait for each other, as two edits of one file do: for at most `text: lock_timeout` seconds, 30 by default, and then the second one fails.
- When others who may push are not to change everything, name what their commits may change here, as arguments after the folder or as `incoming:` of `Sync.new`: `claude_rb sync notes inbox '!settings.json'` merges only changes below the folder `inbox`, and none in a file or folder named `settings.json`, in any letter case and at any depth. A folder is written exactly as in the repository. A name that a system can read as another one is refused too, such as `SETTIN~1.JSO` or one with a dot at its end. For a change that is not allowed, or a link or a submodule, nothing here changes, and the message names the files; the own change stays committed and is not pushed. Read `git diff HEAD...@{upstream}`, and run `git merge` to take all of it over. It works only with `remote: merge`, and is no setting of `.claude_rb.yml`: others could change that file, and it would hold in their clones too.
- A folder that is not ready is refused before anything changes: no repository, a folder inside a larger repository, an unfinished merge or rebase, no branch, no upstream, or no Git identity. `Repository::Error` says how to fix it.
- The command prints a refusal on one line of the error output, and exits with status 1.

To run it without a person, call the command from anything that runs commands:

- a scheduled task: `0 * * * * claude_rb sync "$HOME/notes"` in a crontab, or a task in the Windows Task Scheduler;
- an editor or an agent that runs a command after its work, such as a Stop hook in the `settings.json` of Claude Code:

```json
{
  "hooks": {
    "Stop": [
      { "hooks": [{ "type": "command", "command": "claude_rb sync path/to/notes", "timeout": 60 }] }
    ]
  }
}
```

## Backup

`claude_rb backup FOLDER REMOTE` copies the unfinished work of a repository to a remote, such as a private one next to a public one. It changes no branch, no index and no file of the clone:

```sh
git -C path/to/repository remote add store ADDRESS # once
claude_rb backup path/to/repository store
```

```ruby
require "claude_rb"

ClaudeRuby::Backup.new("path/to/repository", "store").run # the names of the branches on the remote
```

| On the remote | Content |
|---|---|
| `BRANCH` | Every local branch, under its name. |
| `rewritten/BRANCH` | A local branch that does not contain the commit that the remote, or one of its push addresses, has as `BRANCH`, such as one that was rebased or amended after the last backup. `BRANCH` stays there as it was. |
| `detached/WORKTREE` | The commits of a worktree without a branch, when neither a local branch nor the base has them. After a move to other commits, a joining commit keeps the earlier ones. |
| `wip/WORKTREE` | The uncommitted changes of a worktree, with untracked files and without ignored ones, as a commit on its `HEAD`. |

- `WORKTREE` is the folder name of the worktree, with `-` for what a branch name cannot hold, such as the dot of `.notes`. Two copies with one name are refused, and so is a local branch named `wip` or `detached` beside such copies.
- A later copy in `wip/`, `detached/` or `rewritten/` has the earlier one as a parent, unless it contains it already, so it extends it. Without a new change there is no new commit. The branch stays on the remote after the changes are committed; delete it there when it is not needed.
- A branch that is behind the one on the remote, for example after a push from another clone, goes to `rewritten/` too. When a local branch has the name of the copy, a folder of it or a name below it, such as `rewritten/topic`, `rewritten` or `rewritten/topic/more` for `topic`, the backup names the rewritten branch and sends the others. Rename that local branch, and rename it on the remote too when an earlier backup has sent it: a remote branch such as `rewritten` still blocks the copy there. Do not only delete it on the remote, because it can have commits that the local branch lacks. Where the remote cannot rename a branch, create a new one there at the same commit first, and then delete the old one.
- No push is forced. A branch that the remote refuses is named, and so is a branch or a worktree that cannot be read or copied. The other branches still go out. A remote whose objects have another format than the clone, such as SHA-256 for a SHA-1 clone, is refused before any copy, also when only one of several push addresses has it: nothing goes to the others. An empty remote does not show its format: Git refuses its push, and the error names the folder, the remote and the answer of Git.
- The checks are those of `sync:`, by default `secrets`. They read everything that REMOTE does not have now. For a clone with a long published history, name a branch of another remote whose commits count as published, as the last `git fetch` showed them: `push: base: origin/main` in `.claude_rb.yml`, or `Backup.new(folder, remote, base: "origin/main")`. Name only a base that everyone who reads REMOTE may read.
- It works in every state of a worktree, also in an unfinished merge. It does not copy a stash, the files of a repository inside the worktree, such as a submodule or another clone (back that one up by itself), or changes of files that are marked `skip-worktree` or `assume-unchanged`. It needs Git 2.36. For a clone made with `--separate-git-dir`, start it in the clone, not in a linked worktree: Git does not know there where the clone is, and the backup ends with an error that names it.

## Push

`claude_rb push FOLDER` pushes the commits of the checked-out branch to the branch of the same name, after its checks, and reads the commit ID back from the remote. It commits nothing, works with any Git host, and never forces a push:

```sh
claude_rb change path/to/repository # the ID of the change, for a review
claude_rb push path/to/repository   # prints the commit ID that the remote has
```

```ruby
require "claude_rb"

push = ClaudeRuby::Push.new("path/to/repository")
push.run           # the commit ID that the remote has
push.tag("v1.2.0") # an annotated tag, whose commit a branch of the remote holds
```

A repository can ask for reviews before a push, for example where no service reviews its pull requests:

```yaml
push:
  base: origin/main
  checks: [secrets, reviews]
  reviewers: [alice, bob]
  review_folder: ../reviews
```

- A reviewer can be a person or a program. `ClaudeRuby::Reviews.new(folder).save(change, reviewer, text)` keeps a report as `FOLDER/CHANGE/REVIEWER.md`, with the name of the reviewer in lower case, and the author writes what became of each finding into `FOLDER/CHANGE/answers.md`. The check `reviews` refuses the push until every file exists and has text.
- The change is named by what it changes since the base, not by its commits. A new commit message, a commit of the staged changes, a rebase or a merge of the base keeps the ID when the changed lines and the three lines around them stay as they are. Lines that the base adds or removes between two nearby changes can also give a new ID. Another line, blank, newline, binary file or file mode gives a new ID, which needs new reviews. Line numbers do not count, so the same edit in another place with the same three lines around it keeps the ID.
- `claude_rb change` also counts staged changes, so that a review can take place before the commit, and refuses an unresolved conflict. `claude_rb push` counts the commits, because it sends nothing else. A branch that changes nothing needs no review.
- The remote is the one of `branch.NAME.pushRemote` or `remote.pushDefault`, then that of an upstream with the name of the branch, then the only one, then `origin`. The branch goes to a branch of its own name, whatever `push.default` says, and that branch becomes its upstream, also in place of another one on the same remote, such as `origin/main`. With a configured push remote, or an upstream on another remote, the upstream stays, so `git pull` still reads it. The remote can also be an address without a name; it has no default branch, so `reviews` and `claude_rb change` then need `base`.
- The other checks are those of `sync`: `secrets` reads each commit that neither the remote nor the base has, and gets the commits of others from the remote only when it finds something, and `private` refuses a public GitHub repository.
- The base is a branch of a remote, such as `origin/main`. A local branch is refused, because it can hold commits that no check has seen. A push sends the branch alone: no tags and no submodules.
- A review covers the difference to the base. A file that one commit adds and a later one removes is not part of it, though the push sends it; `secrets` reads it. The commits of the base count as published, as the last `git fetch` showed them, also when the base is on another remote than the push: name a base that everyone who reads the push may read.
- Keep the reports outside the repository, or in an ignored folder: a report that is committed changes the ID that it names. A new report sets older answers aside, so its findings need new ones.
- `review_folder` can be a pattern of `Dir.glob`, such as `../items/*/reviews` or `../{,items/*/}reviews`, when each piece of work keeps its reports in a folder of its own. The reports of one change and their answers belong in one of these folders.
- A push with force, and the deletion of a remote branch, are not offered: run `git` for them.
- `Push#tag` works without a checked-out branch. Its commit must be on a branch at every address of the remote, and the checks read the message of the tag. It needs no review, because the reviews belong to the push of the branch.
- The check shows that the reports exist, not that they are right.

## GitHub

`Draft`, `PR` and `Issue` prepare and send GitHub text through `Gh`, the one boundary around the `gh` CLI. Post GitHub text only through them, never from a body built in a shell pipeline: a draft always holds LF, `Gh` sends LF, and every method that sends reads the text back. No method asks the user: show the text that `preview` or `Draft#text` returns, ask, and only then call a method that sends.

```ruby
require "claude_rb"

issue = ClaudeRuby::Draft::Post.read("drafts/issue.md")         # title from line 1 ("# " or "Title: " dropped)
issue.body.findings                                             # => [] when the draft is clean
filed = ClaudeRuby::Issue.file("owner/repo", issue, labels: %w[P2])
filed.missing_labels                                            # labels GitHub refused, to report
comment = ClaudeRuby::Issue.comment("owner/repo", 41, ClaudeRuby::Draft.read("drafts/comment.md")) # read back and compared; comment.url
related = ClaudeRuby::Issue.search("owner/repo", %w[Dispose read-only])   # Issue::Found items, open and closed, by number
unfiled = ClaudeRuby::Issue.unfiled("owner/repo", [issue], author: "me") # drafts whose title no filed issue has
post = ClaudeRuby::Draft::Post.read("drafts/pr.md")
post = post.with(body: post.body.fill("#<issue>", "##{filed.number}", count: 2))
pr = ClaudeRuby::PR.open("owner/repo", base: "main", head: "me:topic", post:)
draft = ClaudeRuby::Draft.read("drafts/pr-body-v2.md")
preview = pr.preview(draft)                                     # text, removed and added lines; sends nothing
pr.update(draft)                                                # PATCH, then reads the body back and compares
pr.threads.reject(&:resolved).each do |thread|
  pr.reply(thread, ClaudeRuby::Draft.new("Fixed in abc1234."))
  pr.resolve(thread)
end
watch = ClaudeRuby::Watch.new("owner/repo", 42)
event = watch.wait(:review, :checks, timeout: "30m")            # Watch::Event, or nil when the timeout ends the wait
event&.conclusion                                               # "success" or "failure" for :checks; read the PR next
yesterday = ClaudeRuby::PR.search(author: "me", created: Time.now.utc.to_date - 1) # PR::Found items, oldest first
```

- `Draft.new(text, rules:)` and `Draft.read(path, rules:)` take the `Words` rules that apply. `Draft.read` takes them from the setting `draft: rules` when the call names none. A repository that adds attribution lines to its pull requests leaves `attribution` out.
- `Draft#fill(placeholder, value, count:)` replaces a placeholder literally, and raises `Draft::Error` unless it occurs exactly `count` times.
- `PR.open`, `update`, `reply`, `Issue.file` and `Issue.comment` refuse a draft with findings (`Draft::Error`, every finding listed) and send nothing.
- `Gh::Error` names the command and the message from `gh`; `PR.open`, `update`, `Issue.file` and `Issue.comment` raise it too when the body read back differs from the draft by any byte, a CR included.
- `PR.search(author:, created:)` lists the pull requests that the author created on one UTC day, as `PR::Found` (`repo`, `number`, `title`, `state`, `url`), oldest first. `created` is a `Date`; any other value raises `ArgumentError` and sends nothing.
- `Issue.search(repo, terms)` lists the issues, open and closed, that match any term, each once, as `Issue::Found` (`number`, `title`, `state`, `url`), by number: the duplicate search before filing. No terms raise `ArgumentError` and send nothing.
- `Issue.unfiled(repo, posts, author:)` returns the posts whose title matches no issue the author filed, open or closed, so a list of unfiled drafts comes from the tracker, not from notes.
- `Watch#wait(*events, timeout:)` waits with `gh event listen` for the first of `:review`, `:state`, `:head`, `:conflict` and `:checks` (the table `Watch::EVENTS`), and returns a `Watch::Event` (`type`, `api_url`, `conclusion`), or nil when the timeout ends the wait. The timeout is seconds or a gh duration (`"30m"`). An unknown name, or a timeout of another type, raises `ArgumentError` and sends nothing; gh output that is not a known event raises `Gh::Error`, which quotes it. Events are thin and earlier ones are not replayed: read the pull request after each event. `Gh::Error#status` is gh's exit status. `GH_HOST` names another GitHub host, as it does for `gh`.

## Usage

`ClaudeRuby::Usage` reads the JSON that Claude Code sends to a status line command, and keeps the used shares of the 5-hour and weekly rate limits. A status line script saves them where a session can read them:

```ruby
require "claude_rb"

usage = ClaudeRuby::Usage.from_status(ClaudeRuby::Text.stdin)
usage.save(File.join(Dir.home, ".claude", "usage.json"))
$stdout.binmode
print usage.line # 5h 37% · 7d 12%
```

- `from_status(json_text)` gives a nil window when the input, its `rate_limits` object or the window is absent; `line` shows such a share as `?`.
- `save` writes nothing when no window is known (`known?` is false), so the file keeps the shares saved last.
- `to_h` and the saved file hold `used_percentage` and `resets_at` (Unix seconds) for each window; the file also holds `written_at`.
- The rate limits are percentages: the `rate_limits` object holds no token counts.
- `from_paste(text, now:)` reads the text that `/usage` prints, also inside a longer prompt, so a prompt hook can save the shares a user pastes. The 5-hour reset is `now` plus the printed countdown; the weekly reset is the printed local day and time, in the next year when that date is earlier than `now`. A text without a block gives a nil window, and `save` then keeps the file.

```ruby
require "claude_rb"

paste = "5-hour limit\n13%\nResets at 19:40\nin 4h 35m\nWeekly limit\n83%\nResets Tue 22 Dec at 14:00\n"
usage = ClaudeRuby::Usage.from_paste(paste, now: Time.local(2026, 12, 21, 15, 5))
puts usage.line # 5h 13% · 7d 83%
```

## Dotnet

`ClaudeRuby::Dotnet` is the one boundary around the `dotnet` CLI. `build(project, log:)` builds in Release, or in the `configuration:` of the call; `test(project, filter:, trx:, log:)` runs the built tests (`--no-build`) that match the filter, with a trx logger. Both save the whole output as LF text in `log`, and return a `Dotnet::Result` (`status`, `summary`, `log`, `success?`): a failed build or test is a result, not an exception, and a missing `dotnet` raises `Command::Missing`. `command:` replaces `["dotnet"]`, for a stand-in in tests.

```sh
script=$(claude_rb script demo/build-and-test <<'RUBY'
require "claude_rb"

project, filter = ARGV
build = ClaudeRuby::Dotnet.build(project, log: "logs/build.log")
abort build.summary unless build.success?
puts ClaudeRuby::Dotnet.test(project, filter:, trx: "logs/test.trx", log: "logs/test.log").summary
RUBY
)
ruby "$script" test/App.Tests/App.Tests.csproj "FullyQualifiedName~Parsing"
```

## Mutant

`ClaudeRuby::Mutant` proves that a check fails without the code it tests. `Mutant.run(changes) { ... }` applies every `Mutant::Change` (`path`, `from`, `to`) in one all-or-nothing edit, where each `from` must occur exactly once, runs the block, and gives every file its original bytes back, also when the block raises. It returns the block's value. The files are not locked during the block: a file that another program changed meanwhile keeps that change, and `EditError` names it, because the mutant can still be in it.

```sh
script=$(claude_rb script demo/prove-checks <<'RUBY'
require "claude_rb"

change = ClaudeRuby::Mutant::Change.new(path: ARGV[0], from: "old text", to: "mutant")
during = ClaudeRuby::Mutant.run([change]) { ClaudeRuby::Text.read(ARGV[0]) } # a test run goes here
print during, ClaudeRuby::Text.read(ARGV[0]) # mutant, then old text again
RUBY
)
ruby "$script" path/to/file
```

- **Mutants in one build:** several mutants can share one build when each test exercises exactly one check, because its input passes every other check (a valid start with an end before it; a negative start with a valid end). Name the test that each mutant fails. When two checks can fail the same test, give each mutant its own build.

## Types

Every method, attribute and constant in `lib/` carries its RBS type in a comment, in the inline RBS syntax of rbs 4: `#: (parameters) -> result` on the line above a `def`, and a trailing `#: Type` on an attribute or a constant. The `Data` classes, whose attributes inline RBS cannot read from `Data.define`, and the small interfaces that callers implement (`_Check`, `_SyncCheck`, `_Renamer`, `_Renderer`, `_Output`) are declared in `sig/claude_rb.rbs`. Steep checks the code against these types, and CI runs the check on every push:

```sh
bundle exec rake typecheck
```

- `_Check` is any object with `call(Hash[String, String]) -> boolish`: it gets `{path => copy}` and returns true when the copies are correct.
- `_Renderer` is any object with `render(String) -> void`, such as the fake renderer of the tests.
- Inline RBS does not read `class << self`, `Data.define` attributes or visibility, so module functions are written `def self.name`, and private helpers appear in the signatures as public.

The public methods, generated from these signatures by `rake docs`; `test/types_test.rb` fails when the text is not current:

```sh
bundle exec rake docs
```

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

## Architecture

`Config`, `Command`, `Lf` and `Path` are the base: `Config` reads the settings for every part that has some, and `Command` starts every external program. `Uml`, `Dotnet` and `Mutant` go through `Text`, and the `claude_rb` command (`Cli`) uses `Text`, `Commit`, `Scripts`, `Sync`, `Push` and `Backup`.

`Text`: scripts call `Text`, which yields a `Buffer` to the edit block.

```mermaid
classDiagram
  %% allow members Buffer: one method per kind of edit, each checking its anchor count
  %% allow members Text: the file facade, one method per file operation
  %% allow dependencies Text: facade over the buffer, the transaction, the lock, the read log, the settings, paths, LF and its error
  %% layer Facade: Text
  %% layer Edit: Buffer, Transaction, FileLock
  %% layer Settings: Config, ReadLog
  %% layer Base: Lf, Path, EditError
  %% layer System: Busy
  class Text {
    +read(path) String
    +edit(path, check, crlf)
    +edit_all(paths, check, crlf)
    +create(path, text)
    +write(path, text, crlf)
    +lf!(paths)
    +stdin() String
    +lines(path, range) String
  }
  class Buffer {
    +text String
    +content() String
    +replace(anchor, replacement, count)
    +replace_line(line, replacement, count)
    +insert_after(anchor, addition, count)
    +insert_before(anchor, addition, count)
    +insert_after_line(line, addition, count)
    +insert_before_line(line, addition, count)
    +delete(anchor, count)
  }
  class Transaction {
    +commit()
  }
  class Lf {
    +lf(text) String
  }
  class Path {
    +from(path) String
    +target(path) String
    +identity(path) String
    +bytes(path) String
  }
  class FileLock {
    +hold(paths)$ Object
  }
  class ReadLog {
    +read(path, bytes)$
    +read_part(path, bytes)$
    +seen(path)$ Integer
    +digest(bytes)$ Integer
  }
  class Busy {
    +retry()$ Object
  }
  class EditError
  Text ..> Buffer : yields
  Text ..> Transaction : replaces files
  Text ..> FileLock : holds the files
  Text ..> ReadLog : refuses old text
  Text ..> Busy : reads
  FileLock ..> Config : reads lock_timeout
  FileLock ..> Path : names the file
  FileLock ..> EditError : raises
  ReadLog ..> Path : names the file
  Transaction ..> Busy : moves
  Path ..> Busy : reads bytes
  class Config {
    +for(path, name)$ Hash
    +section(path, name)$ Hash
    +choice(names, known, what, place)$ Array
  }
  Text ..> Config : reads crlf
  Config ..> Path : converts paths
  Transaction ..> EditError : raises
  Transaction ..> Path : follows links
  Text ..> Path : converts paths
  Text ..> Lf : writes LF
  Text ..> EditError : raises
  Buffer ..> Lf : new text
  Buffer ..> EditError : raises
  StandardError <|-- EditError
```

`Command` and `Diff` replace shell redirection and `diff`; `Cli` holds the subcommands of `claude_rb` in one table, which also writes the usage.

```mermaid
classDiagram
  %% allow dependencies Mutant: restores each file itself, under the lock and only over its own mutant
  %% layer Program: Cli
  %% layer Library: Text, Commit, Diff, Scripts, Usage, Dotnet, Mutant, Signatures
  %% layer Base: Command, Lf, FileLock, Transaction, Path, EditError
  class Cli {
    +COMMANDS Hash
    +run(argv, err)$ Integer
  }
  class Scripts {
    +save(target, text, root, time)$ String
  }
  class Usage {
    +from_status(json_text)$ Usage
    +from_paste(text, now)$ Usage
    +to_h() Hash
    +line() String
    +save(path, time)
  }
  class Command {
    +capture(command, chdir, input)$ String
    +bytes(command, chdir, input)$ String
    +combined(command)$ Array
  }
  class Diff {
    +lines(before, after)$ Array
  }
  class Change {
    +sign String
    +line Integer
    +text String
  }
  Cli ..> Text : reads stdin, writes files
  Cli ..> Commit : checks messages
  Cli ..> Scripts : saves scripts
  Scripts ..> Text : creates files
  Command ..> Lf : returns LF
  Diff *-- Change : lists
  Usage ..> Text : writes the file
  class Dotnet {
    +build(project, log, configuration, command)$ Result
    +test(project, filter, trx, log, configuration, command)$ Result
  }
  class Mutant {
    +run(changes)$ Object
  }
  Dotnet ..> Text : writes the log
  Dotnet ..> Command : runs dotnet
  Mutant ..> Text : edits all or nothing
  Mutant ..> FileLock : holds a file to restore
  Mutant ..> Transaction : restores the original
  Mutant ..> Path : converts paths
  Mutant ..> EditError : names a changed file
  class Signatures {
    +scan(root)$ Array
    +markdown(entries)$ String
    +fill(text, generated)$ String
  }
  Signatures ..> Text : reads lib files
```

`Sync`: `Repository` is the one boundary around `git`, and each check is one row of `Sync::CHECKS`.

```mermaid
classDiagram
  %% layer Program: Cli
  %% layer Library: Sync
  %% layer Checks: Check, SecretCheck, PrivateCheck
  %% layer Repository: Repository
  %% layer Base: Secrets, Command, Gh, Config, FileLock, Originals, Incoming
  %% allow dependencies Sync: facade over the settings, the checks, the lock and the repository
  %% allow members Repository: one method per step of a commit and its push, each a few Git commands
  class Cli {
    +run(argv, err)$ Integer
  }
  class Sync {
    +CHECKS Hash
    +run() Array
  }
  class Check {
    <<interface>>
    +findings(repository) Array
  }
  class SecretCheck
  class PrivateCheck
  class Originals {
    +restore() Array
  }
  class Repository {
    +stage() Array
    +unstage()
    +commit(message)
    +push()
    +merge_upstream()
    +unsent?() Boolean
    +outgoing_lines() Array
    +remote_urls() Array
  }
  class Incoming {
    +allow?(mode, path) Boolean
  }
  class Secrets {
    +findings(text)$ Array
  }
  class Command {
    +capture(command, chdir, input)$ String
    +bytes(command, chdir, input)$ String
    +combined(command)$ Array
  }
  class Gh {
    +json(args) Hash
  }
  class Config {
    +for(path, name)$ Hash
    +choice(names, known, what, place)$ Array
  }
  Cli ..> Sync : runs
  Sync ..> Config : reads settings
  Sync ..> Check : asks each
  Sync ..> Repository : commits, merges and pushes
  class FileLock {
    +hold(paths)$ Object
  }
  Sync ..> FileLock : one run at a time
  Check <|.. SecretCheck
  Check <|.. PrivateCheck
  SecretCheck ..> Secrets : scans
  SecretCheck ..> Repository : reads lines
  PrivateCheck ..> Repository : reads the addresses
  PrivateCheck ..> Gh : reads the visibility
  Repository ..> Command : runs git
  Repository ..> Originals : takes a stop back
  Sync ..> Incoming : builds from the call
  Repository ..> Incoming : asks for each change
```

```mermaid
flowchart TD
  ready{"folder ready?"} -- no --> refuse["raise Repository::Error, nothing changed"]
  ready -- yes --> stage["git add -A"]
  stage --> changed{"changes?"}
  changed -- yes --> checks{"every check passes?"}
  checks -- no --> unstage["unstage, raise Sync::Error"]
  checks -- yes --> commit["commit the changes"]
  commit --> mode{"remote: merge?"}
  changed -- no --> mode
  mode -- yes --> merge["fetch, try the merge, merge; a conflict, an untracked file in the way or a change that is not allowed: raise Repository::Error"]
  mode -- no --> waiting{"a waiting commit?"}
  merge --> waiting
  waiting -- no --> done["return the paths"]
  waiting -- yes --> again{"not checked since the fetch: every check passes?"}
  again -- no --> unstage
  again -- yes --> push["git push, never forced"]
  push --> done
```

`Push`: `Outgoing` is the `Repository` that is sent to the push remote: a `Branch`, to the branch of its own name, or a `Tag`. `Push` adds the check `reviews` to the checks of `Sync`, and asks every check about both.

```mermaid
classDiagram
  %% allow dependencies Push: facade over the branch, the tag, the checks and the settings
  %% layer Program: Cli
  %% layer Library: Push
  %% layer Checks: ReviewCheck, Sync
  %% layer Repository: Branch, Tag, Reviews
  %% layer Base: Outgoing, Repository, Difference, Text, Config
  class Cli {
    +run(argv, err)$ Integer
  }
  class Push {
    +CHECKS Array
    +run() String
    +tag(name) String
    +change() String
  }
  class ReviewCheck {
    +findings(outgoing) Array
  }
  class Sync {
    +CHECKS Hash
  }
  class Branch {
    +commit_id String
    +change_id() String
    +staged_change_id() String
  }
  class Tag
  class Outgoing {
    <<abstract>>
  }
  class Reviews {
    +save(change, reviewer, text) String
    +missing(change, reviewers) Array
    +missing(folder, change, reviewers)$ Array
    +check_reviewers(names)
  }
  class Difference {
    +id() String
  }
  class Repository {
    +push()
    +outgoing_lines() Array
    +remote_urls() Array
  }
  Cli ..> Push : runs
  Push ..> Config : reads settings
  Push ..> Sync : takes the shared checks
  Push ..> ReviewCheck : asks
  Push ..> Branch : pushes
  Push ..> Tag : pushes
  ReviewCheck ..> Branch : reads the change
  ReviewCheck ..> Reviews : looks for the reports
  Repository <|-- Outgoing
  Outgoing <|-- Branch
  Outgoing <|-- Tag
  Branch ..> Difference : names the change
  Reviews ..> Text : keeps the reports
```

```mermaid
sequenceDiagram
  participant Caller
  participant Push
  participant ReviewCheck
  participant Branch
  participant Remote
  Caller->>Push: run
  Push->>Branch: new, reads the commit once
  Push->>ReviewCheck: findings(branch)
  ReviewCheck->>Branch: change_id
  alt a report or the answers are missing
    Push-->>Caller: raise Push::Error, nothing pushed
  else every check passes
    Push->>Branch: push
    Branch->>Remote: git push COMMIT:refs/heads/NAME, never forced
    Branch->>Remote: git push --dry-run, what is still missing
    Branch-->>Caller: the commit ID, or Repository::Error when it differs
  end
```

`Backup`: `Copies` is the `Outgoing` with several branches, and `Files` gives the tree of the files of a worktree, through an index of its own.

```mermaid
classDiagram
  %% layer Program: Cli
  %% layer Library: Backup
  %% layer Checks: Sync
  %% layer Repository: Copies, Worktree, Files
  %% layer Base: Outgoing, Repository, FileLock, Config
  class Cli {
    +run(argv, err)$ Integer
  }
  class Backup {
    +run() Array
  }
  class Sync {
    +checks(names, gh)$ Array
  }
  class Copies {
    +outgoing_lines() Array
    +learn_published() Boolean
    +push() Array
  }
  class Worktree {
    +folder String
    +head String
    +detached Boolean
    +name() String
  }
  class Files {
    +tree() String
  }
  class Outgoing {
    <<abstract>>
  }
  class Repository
  class FileLock {
    +hold(paths)$ Object
  }
  class Config {
    +for(path, name)$ Hash
  }
  Cli ..> Backup : runs
  Backup ..> Sync : takes the checks
  Backup ..> Copies : checks and pushes
  Backup ..> FileLock : one run at a time
  Backup ..> Config : reads settings
  Copies ..> Worktree : lists
  Copies ..> Files : reads the trees
  Repository <|-- Outgoing
  Repository <|-- Files
  Outgoing <|-- Copies
```

`Uml`: the `ClaudeRuby::Uml` facade renders through the `Mmdc` boundary, which tests replace with a fake renderer, and reviews through `Diagram` and `Review`.

```mermaid
classDiagram
  %% allow dependencies Uml: facade over the renderer, the parser, the review, the settings and the file reader
  %% layer Facade: Uml
  %% layer Review: Review
  %% layer Model: Diagram, Mmdc
  %% layer Base: Text, Config, Command, RenderError, DesignError
  class Uml {
    +blocks(text) Array
    +diagrams(path) Array
    +run(paths, renderer) Integer
    +check(paths, renderer, limits) Integer
    +review(source, limits) Array
  }
  class Mmdc {
    +render(source)
  }
  class Diagram {
    +types Array
    +members Hash
    +edges Array
    +layers Array
    +parse(source)$ Diagram
    +allowed?(rule, type) Boolean
  }
  class Review {
    +findings(diagram, limits)$ Array
  }
  class RenderError
  class DesignError
  Uml ..> Mmdc : renders
  Uml ..> Diagram : parses
  Uml ..> Review : reviews
  Uml ..> Text : reads
  Uml ..> Config : reads limits
  Mmdc ..> Command : runs mmdc
  Uml ..> RenderError : wraps
  Uml ..> DesignError : raises
  Mmdc ..> RenderError : raises
  Review ..> Diagram : reads
```

`Commit` and the GitHub classes share the text rules of `Words`. `PR` and `Issue` reach GitHub only through `Gh`.

```mermaid
classDiagram
  %% allow members PR: one method per pull request operation, each a single gh call
  %% layer Workflow: PR, Issue, Commit, Watch
  %% layer Text: Post, Draft
  %% layer Rules: Words, Gh
  %% layer Base: Config, Command, Lf
  class Words {
    +findings(text, rules)$ Array
  }
  class Commit {
    +lines Array
    +subject() String
    +findings(rules) Array
    +read(path, folder)$ Commit
    +rules_from(path)$ Array
  }
  class Draft {
    +text String
    +rules Array
    +read(path, rules)$ Draft
    +findings() Array
    +clean!() Draft
    +fill(placeholder, value, count) Draft
    +stored_as?(posted) Boolean
  }
  class Post {
    +title String
    +body Draft
    +read(path, rules)$ Post
  }
  class Gh {
    +run(args, input) String
    +json(args) Hash
  }
  class PR {
    +body() String
    +preview(draft) Preview
    +update(draft) String
    +threads() Array
    +reply(thread, draft)
    +resolve(thread)
    +open(repo, base, head, post, gh)$ PR
    +search(author, created, gh)$ Array
  }
  class Watch {
    +wait(events, timeout) Event
  }
  class Issue {
    +file(repo, post, labels, gh)$ Filed
    +comment(repo, number, draft, gh)$ Comment
    +search(repo, terms, gh)$ Array
    +unfiled(repo, posts, author, gh)$ Array
  }
  class Lf {
    +lf(text)$ String
  }
  Commit ..> Words : checks
  Draft ..> Words : checks
  Draft ..> Lf : stores LF
  Post *-- Draft : body
  Gh ..> Command : runs gh
  Commit ..> Config : reads settings
  Draft ..> Config : reads settings
  PR ..> Post : opens
  Issue ..> Post : files
  PR ..> Draft : sends clean
  PR ..> Gh : runs
  Issue ..> Draft : sends clean
  Issue ..> Gh : runs
  Watch ..> Gh : listens
```

`PR.update` sends a clean draft and proves that GitHub stored it:

```mermaid
sequenceDiagram
  participant Agent
  participant PR
  participant Draft
  participant Gh
  Agent->>PR: preview(draft)
  PR->>Gh: api repos/o/r/pulls/N
  PR-->>Agent: text, removed, added
  Note over Agent: show the text, ask the user
  Agent->>PR: update(draft)
  PR->>Draft: clean!, else raise Draft::Error
  PR->>Gh: api -X PATCH -F body=@- (stdin)
  PR->>Gh: api repos/o/r/pulls/N
  alt body differs
    PR-->>Agent: raise Gh::Error
  end
```

`Text.edit` and `Text.edit_all` change the files once, after all changes in the block succeed and every copy passes the check:

```mermaid
sequenceDiagram
  participant Script
  participant Text
  participant FileLock
  participant Buffer
  participant Transaction
  participant Disk
  Script->>Text: edit(path) { |file| ... }
  Text->>FileLock: hold(paths), wait, else raise EditError
  Text->>Disk: binread, UTF-8
  Text->>Text: refuse CR, or keep CRLF as the setting says
  Text->>Buffer: new(path, text)
  Text->>Script: yield buffer
  Script->>Buffer: replace / replace_line / insert_* / delete
  Buffer->>Buffer: check anchor count, else raise EditError
  Script-->>Text: block returns
alt text changed
  Text->>Transaction: commit(changed texts, check)
  Transaction->>Disk: binwrite each copy, with the newlines of its file
  Transaction->>Transaction: check copies, else raise EditError
  Transaction->>Disk: compare the files with the bytes read, else raise EditError
  Transaction->>Disk: copy originals to backups, rename copies into place
  alt a rename fails
    Transaction->>Disk: rename backups back
  end
  Transaction->>Disk: delete backups and copies
end
Text->>FileLock: release
```

## Tests

```sh
rake test   # or: for test in test/*_test.rb; do ruby -Ilib "$test"; done
```

Change a helper only together with a test for the change.
