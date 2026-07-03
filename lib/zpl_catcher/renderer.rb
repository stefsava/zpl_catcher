# frozen_string_literal: true

module ZplCatcher
  module Renderer
    Result = Struct.new(:success?, :png_path, :pdf_path, :error_message, keyword_init: true)

    def self.for(configuration, database, logger)
      if configuration.dig("renderer", "enabled")
        Renderers::LabelaryRenderer.new(configuration, database, logger)
      else
        Renderers::NullRenderer.new(configuration, database, logger)
      end
    end
  end
end
