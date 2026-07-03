# frozen_string_literal: true

module ZplCatcher
  module Renderers
    class NullRenderer
      def initialize(configuration, database, logger)
        @configuration = configuration
        @database = database
        @logger = logger
      end

      def render(job)
        @database.update_job(job.uuid, render_status: "disabled")
        @logger.info("rendering disabled uuid=#{job.uuid}")
        EventBus.broadcast("render_disabled", uuid: job.uuid)
        Renderer::Result.new(success?: true)
      end
    end
  end
end
