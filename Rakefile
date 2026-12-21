require "rake/testtask"
require_relative "lib/claude_rb/version"

Rake::TestTask.new(:test) do |task|
  task.libs << "lib"
  task.test_files = FileList["test/*_test.rb"]
end

desc "Build pkg/claude_rb-#{ClaudeRuby::VERSION}.gem"
task :build do
  mkdir_p "pkg"
  sh "gem", "build", "claude_rb.gemspec", "--output", "pkg/claude_rb-#{ClaudeRuby::VERSION}.gem"
end

desc "Check lib/ against its inline RBS types with Steep"
task :typecheck do
  sh "steep", "check"
end

desc "Regenerate the API reference in README.md and CLAUDE_README.md from the inline signatures"
task :docs do
  require_relative "lib/claude_rb"
  generated = ClaudeRuby::Signatures.markdown(ClaudeRuby::Signatures.scan(__dir__))
  %w[README.md CLAUDE_README.md].each do |path|
    ClaudeRuby::Text.edit(path) { |file| file.replace(ClaudeRuby::Signatures::REGION, generated) }
  end
end
task default: %i[test typecheck]
