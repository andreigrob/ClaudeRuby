# Contributing

- Run the tests with `bundle exec rake test`. Every change comes with a test.
- Prove each new check with a mutant: change the code so the check is gone, and show that a test fails.
- Change `CLAUDE_README.md` and `README.md` in the same commit as the code they describe. Their examples, command lines and diagrams are tested.
- Write LF only. Edit files with `ClaudeRuby::Text`.
- Commit messages follow the rules in `.claude_rb.yml`. Install the hook with `printf '#!/bin/sh\nexec ruby -Ilib exe/claude_rb commit-msg "$1"\n' > .git/hooks/commit-msg`.
- A release bumps `ClaudeRuby::VERSION`, adds a `CHANGELOG.md` entry, tags `vX.Y.Z`, and pushes the gem built by `rake build`.

## Design a feature for any user

- Name it after the general task, and let it work without setup, with neutral defaults.
- Do not require a certain host, program, operating system or remote name, unless the user opts in.
- Put policy (messages, rules, limits, checks) in `.claude_rb.yml`: add the setting to `Config::SETTINGS`, and document it under "Settings" in `CLAUDE_README.md`; a test compares the two. An argument of the call wins over the file.
- State in one line of an error message what is wrong and how to fix it, also when a program is not installed.
- Start each external program through its one class, on top of `Command`.
- Keep personal names, paths and project names out of code, messages, examples and tests.
