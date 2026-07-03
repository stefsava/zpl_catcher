# frozen_string_literal: true

require_relative "test_helper"

class TCPServerTest < Minitest::Test
  include TestSupport

  ZPL = "^XA^FO50,50^ADN,36,20^FDAuto Forward^FS^XZ"

  def test_auto_forward_sends_original_zpl_after_receiving_job
    with_tmpdir do |dir|
      printer = ::TCPServer.new("127.0.0.1", 0)
      printer_port = printer.addr[1]
      received = Queue.new
      printer_thread = Thread.new do
        socket = printer.accept
        received << socket.read
        socket.close
      end

      listener_probe = ::TCPServer.new("127.0.0.1", 0)
      zpl_port = listener_probe.addr[1]
      listener_probe.close

      config, db, storage, renderer, real_printer, = build_context(
        dir,
        "server" => {
          "zpl_host" => "127.0.0.1",
          "zpl_port" => zpl_port,
          "tcp_read_timeout_seconds" => 1
        },
        "renderer" => { "enabled" => false },
        "real_printer" => {
          "enabled" => true,
          "default_host" => "127.0.0.1",
          "default_port" => printer_port,
          "auto_forward_enabled" => true
        }
      )
      server = ZplCatcher::TCPServer.new(config, storage, renderer, real_printer, silent_logger)
      server.start

      client = TCPSocket.new("127.0.0.1", zpl_port)
      client.write(ZPL)
      client.close

      assert_equal ZPL, received.pop
      deadline = Time.now + 2
      jobs = []
      until Time.now > deadline
        jobs = db.list_jobs
        break if jobs.any? && db.find_job(jobs.first.uuid)["forward_status"] == "forwarded"

        sleep 0.05
      end

      assert_equal 1, jobs.length
      assert_equal ZPL, File.binread(jobs.first.zpl_path)
      assert_equal "forwarded", db.find_job(jobs.first.uuid)["forward_status"]
    ensure
      server&.stop
      printer&.close
      printer_thread&.join(2)
    end
  end
end
