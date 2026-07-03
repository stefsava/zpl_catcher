# frozen_string_literal: true

require "fileutils"
require "json"
require "securerandom"
require "time"

module ZplCatcher
  class Storage
    attr_reader :configuration, :database

    def initialize(configuration, database, logger)
      @configuration = configuration
      @database = database
      @logger = logger
    end

    def create_job(zpl_bytes, source_ip:, source_port:)
      uuid = SecureRandom.uuid
      received_at = Time.now.utc
      dir = File.join(
        @configuration.jobs_dir,
        received_at.strftime("%Y"),
        received_at.strftime("%m"),
        received_at.strftime("%d"),
        uuid
      )
      FileUtils.mkdir_p(dir)

      zpl_path = File.join(dir, "job.zpl")
      File.binwrite(zpl_path, zpl_bytes)

      metadata = {
        uuid: uuid,
        source_ip: source_ip,
        source_port: source_port,
        received_at: received_at.iso8601,
        bytes_count: zpl_bytes.bytesize,
        label_width: @configuration.dig("label", "width"),
        label_height: @configuration.dig("label", "height"),
        label_unit: @configuration.dig("label", "unit")
      }
      File.write(File.join(dir, "metadata.json"), JSON.pretty_generate(metadata))

      job = @database.create_job(
        uuid: uuid,
        source_ip: source_ip,
        source_port: source_port,
        received_at: received_at.iso8601,
        zpl_path: zpl_path,
        png_path: nil,
        pdf_path: nil,
        bytes_count: zpl_bytes.bytesize,
        status: "received",
        render_status: @configuration.dig("renderer", "enabled") ? "pending" : "disabled",
        error_message: nil,
        label_width: @configuration.dig("label", "width"),
        label_height: @configuration.dig("label", "height"),
        label_unit: @configuration.dig("label", "unit"),
        dpmm: @configuration.dig("label", "dpmm"),
        dpi: @configuration.dig("label", "dpi"),
        forward_status: @configuration.dig("real_printer", "enabled") ? "not_forwarded" : "disabled"
      )
      @logger.info("job received uuid=#{uuid} source_ip=#{source_ip} bytes_count=#{zpl_bytes.bytesize}")
      EventBus.broadcast("job_received", uuid: uuid)
      job
    end

    def delete_job(job)
      FileUtils.rm_rf(job.job_dir) if job&.job_dir && File.directory?(job.job_dir)
      @database.delete_job(job.uuid)
      EventBus.broadcast("job_deleted", uuid: job.uuid) if job
    end
  end
end
