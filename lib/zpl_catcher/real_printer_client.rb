# frozen_string_literal: true

require "socket"
require "time"

module ZplCatcher
  class RealPrinterClient
    def initialize(configuration, database, logger)
      @configuration = configuration
      @database = database
      @logger = logger
    end

    def forward(job, host:, port: nil)
      port ||= @configuration.dig("real_printer", "default_port")
      port = port.to_i
      raise ArgumentError, "printer host is required" if host.to_s.strip.empty?

      socket = nil
      socket = Socket.tcp(host, port, connect_timeout: @configuration.dig("real_printer", "connect_timeout_seconds").to_i)
      write_all(socket, job.zpl_bytes)
      socket.close

      forwarded_at = Time.now.utc.iso8601
      @database.update_job(
        job.uuid,
        forward_status: "forwarded",
        forwarded_to_host: host,
        forwarded_to_port: port,
        forwarded_at: forwarded_at,
        forward_error_message: nil
      )
      @logger.info("real printer forward succeeded uuid=#{job.uuid} host=#{host} port=#{port}")
      EventBus.broadcast("forward_succeeded", uuid: job.uuid)
      true
    rescue StandardError => e
      socket&.close rescue nil
      @database.update_job(
        job.uuid,
        forward_status: "failed",
        forwarded_to_host: host,
        forwarded_to_port: port,
        forwarded_at: Time.now.utc.iso8601,
        forward_error_message: e.message
      )
      @logger.error("real printer forward failed uuid=#{job.uuid} host=#{host} port=#{port} error=#{e.class}: #{e.message}")
      EventBus.broadcast("forward_failed", uuid: job.uuid)
      false
    end

    private

    def write_all(socket, bytes)
      timeout = @configuration.dig("real_printer", "write_timeout_seconds").to_i
      offset = 0
      while offset < bytes.bytesize
        ready = IO.select(nil, [socket], nil, timeout)
        raise IOError, "write timeout" unless ready

        offset += socket.write_nonblock(bytes.byteslice(offset..), exception: false).then do |result|
          result == :wait_writable ? 0 : result
        end
      end
    end
  end
end
