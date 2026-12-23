# Type-checks lib/ against the inline RBS annotations in its comments (`# @rbs`, `#:`).
# The Data classes, which inline RBS cannot read from Data.define, are declared in sig/.
D = Steep::Diagnostic

target :lib do
  check "lib", inline: true
  signature "sig"
  library "date", "digest", "fileutils", "json", "open3", "psych", "stringio", "time", "tmpdir", "yaml"
  configure_code_diagnostics(D::Ruby.default)
end
