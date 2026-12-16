# Contributing

- Run the tests with `bundle exec rake test`. Every change comes with a test.
- Prove each new check with a mutant: change the code so the check is gone, and show that a test fails.
- Change `CLAUDE_README.md` and `README.md` in the same commit as the code they describe. Their examples, command lines and diagrams are tested.
- Write LF only. Edit files with `ClaudeRuby::Text`, which refuses CR.
- Commit messages follow the rules in `.claude_rb.yml`. Install the hook with `printf '#!/bin/sh\nexec ruby -Ilib exe/claude_rb commit-msg "$1"\n' > .git/hooks/commit-msg`.
- A release bumps `ClaudeRuby::VERSION`, adds a `CHANGELOG.md` entry, tags `vX.Y.Z`, and pushes the gem built by `rake build`.
