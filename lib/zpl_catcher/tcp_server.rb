# frozen_string_literal: true

require "socket"

module ZplCatcher
  class TCPServer
    def initialize(configuration, storage, renderer, real_printer_client, logger)
      @configuration = configuration
      @storage = storage
      @renderer = renderer
      @real_printer_client = real_printer_client
      @logger = logger
      @threads = []
      @running = false
    end

    def start
      host = @configuration.dig("server", "zpl_host")
      port = @configuration.dig("server", "zpl_port")
      @server = ::TCPServer.new(host, port)
      @running = true
      @accept_thread = Thread.new { accept_loop }
    end

    def stop
      @running = false
      @server&.close rescue nil
      @accept_thread&.join(2)
      @threads.each { |thread| thread.join(2) }
    end

    private

    def accept_loop
      while @running
        socket = @server.accept
        @threads << Thread.new(socket) { |client| handle_client(client) }
      end
    rescue IOError, Errno::EBADF
      nil
    rescue StandardError => e
      @logger.error("tcp accept error #{e.class}: #{e.message}")
      retry if @running
    end

    def handle_client(socket)
      peer = socket.peeraddr
      source_port = peer[1]
      source_ip = peer[3]
      bytes = read_bytes(socket)
      socket.close rescue nil

      if bytes.empty?
        @logger.warn("empty ZPL job ignored source_ip=#{source_ip} source_port=#{source_port}")
        return
      end

      job = @storage.create_job(bytes, source_ip: source_ip, source_port: source_port)
      @renderer.render(job)
      auto_forward(job)
    rescue StandardError => e
      @logger.error("tcp connection error #{e.class}: #{e.message}")
      socket&.close rescue nil
    end

    def read_bytes(socket)
      timeout = @configuration.dig("server", "tcp_read_timeout_seconds").to_i
      max_size = @configuration.dig("server", "max_job_size_bytes").to_i
      data = +""
      data.force_encoding(Encoding::BINARY)

      loop do
        ready = IO.select([socket], nil, nil, timeout)
        break unless ready

        chunk = socket.read_nonblock(16_384, exception: false)
        break if chunk.nil?
        next if chunk == :wait_readable

        data << chunk
        raise "job exceeds max_job_size_bytes=#{max_size}" if data.bytesize > max_size
      end

      data
    end

    def auto_forward(job)
      return unless @configuration.dig("real_printer", "enabled")
      return unless @configuration.dig("real_printer", "auto_forward_enabled")

      host = @configuration.dig("real_printer", "default_host")
      return if host.to_s.empty?

      latest = @storage.instance_variable_get(:@database).find_job(job.uuid)
      @real_printer_client.forward(latest, host: host, port: @configuration.dig("real_printer", "default_port"))
    end
  end
end
