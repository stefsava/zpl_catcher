# frozen_string_literal: true

require "net/http"
require "uri"

module ZplCatcher
  module Renderers
    class LabelaryRenderer
      def initialize(configuration, database, logger)
        @configuration = configuration
        @database = database
        @logger = logger
      end

      def render(job)
        png_path = nil
        pdf_path = nil

        if @configuration.dig("renderer", "generate_png")
          png_path = render_format(job, "image/png", "preview.png")
        end

        if @configuration.dig("renderer", "generate_pdf")
          pdf_path = render_format(job, "application/pdf", "preview.pdf")
        end

        updated = @database.update_job(
          job.uuid,
          status: "rendered",
          render_status: "rendered",
          png_path: png_path,
          pdf_path: pdf_path,
          error_message: nil
        )
        @logger.info("rendering succeeded uuid=#{job.uuid}")
        EventBus.broadcast("render_succeeded", uuid: job.uuid)
        Renderer::Result.new(success?: true, png_path: updated.png_path, pdf_path: updated.pdf_path)
      rescue StandardError => e
        @database.update_job(
          job.uuid,
          status: "render_failed",
          render_status: "failed",
          error_message: e.message
        )
        @logger.error("rendering failed uuid=#{job.uuid} error=#{e.class}: #{e.message}")
        EventBus.broadcast("render_failed", uuid: job.uuid)
        Renderer::Result.new(success?: false, error_message: e.message)
      end

      def build_url(job)
        label = @configuration["label"]
        base = @configuration.dig("renderer", "labelary_base_url").to_s.sub(%r{/\z}, "")
        unit = job["label_unit"].to_s.empty? ? label["unit"] : job["label_unit"]
        width = labelary_dimension(job["label_width"] || label["width"], unit)
        height = labelary_dimension(job["label_height"] || label["height"], unit)
        dpmm = job["dpmm"] || label["dpmm"]
        index = label["default_index"]
        "#{base}/v1/printers/#{dpmm}/labels/#{width}x#{height}/#{index}/"
      end

      private

      def labelary_dimension(value, unit)
        inches = case Configuration.normalize_unit(unit)
                 when "mm"
                   Float(value) / 25.4
                 when "cm"
                   Float(value) / 2.54
                 else
                   Float(value)
                 end
        format_dimension(inches)
      rescue ArgumentError, TypeError
        raise "invalid label dimension #{value.inspect}"
      end

      def format_dimension(value)
        formatted = format("%.4f", value)
        formatted.sub(/0+\z/, "").sub(/\.\z/, "")
      end

      def render_format(job, accept, filename)
        output_path = File.join(job.job_dir, filename)
        return output_path if @configuration.dig("renderer", "cache_enabled") && File.exist?(output_path)

        response = request_with_retry(job, accept)
        unless response.is_a?(Net::HTTPSuccess)
          body = response.body.to_s[0, 500]
          raise "Labelary returned HTTP #{response.code}: #{body}"
        end

        File.binwrite(output_path, response.body)
        output_path
      end

      def request_with_retry(job, accept)
        attempts = @configuration.dig("renderer", "retry_count").to_i + 1
        last_error = nil

        attempts.times do
          return request(job, accept)
        rescue StandardError => e
          last_error = e
        end

        raise last_error
      end

      def request(job, accept)
        uri = URI(build_url(job))
        request = Net::HTTP::Post.new(uri)
        request["Accept"] = accept
        request.body = job.zpl_bytes

        timeout = @configuration.dig("renderer", "request_timeout_seconds").to_i
        Net::HTTP.start(
          uri.hostname,
          uri.port,
          use_ssl: uri.scheme == "https",
          open_timeout: timeout,
          read_timeout: timeout,
          write_timeout: timeout
        ) do |http|
          http.request(request)
        end
      end
    end
  end
end
