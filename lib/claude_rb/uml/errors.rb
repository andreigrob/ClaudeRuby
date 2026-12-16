module ClaudeRuby
  module Uml
    # A diagram that the Mermaid CLI cannot render.
    class RenderError < StandardError; end

    # A class diagram that breaks a design rule: a dependency cycle or a size limit.
    class DesignError < StandardError; end
  end
end
