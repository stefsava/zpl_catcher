# frozen_string_literal: true

require_relative "zpl_catcher/version"
require_relative "zpl_catcher/event_bus"
require_relative "zpl_catcher/configuration"
require_relative "zpl_catcher/database"
require_relative "zpl_catcher/storage"
require_relative "zpl_catcher/print_job"
require_relative "zpl_catcher/renderer"
require_relative "zpl_catcher/renderers/labelary_renderer"
require_relative "zpl_catcher/renderers/null_renderer"
require_relative "zpl_catcher/real_printer_client"
require_relative "zpl_catcher/tcp_server"
require_relative "zpl_catcher/retention"
require_relative "zpl_catcher/web_app"

module ZplCatcher
  class Error < StandardError; end

  def self.root
    File.expand_path("..", __dir__)
  end
end
