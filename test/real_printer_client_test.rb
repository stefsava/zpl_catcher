# frozen_string_literal: true

require_relative "test_helper"

class RealPrinterClientTest < Minitest::Test
  include TestSupport

  ZPL = "^XA^FO50,50^ADN,36,20^FDTest Label^FS^XZ"

  def test_forward_to_fake_tcp_server
    with_tmpdir do |dir|
      _config, db, storage, _renderer, real_printer = build_context(
        dir,
        "real_printer" => { "enabled" => true }
      )
      job = storage.create_job(ZPL.b, source_ip: "127.0.0.1", source_port: 12345)
      received = Queue.new
      server = TCPServer.new("127.0.0.1", 0)
      port = server.addr[1]
      thread = Thread.new do
        socket = server.accept
        received << socket.read
        socket.close
      end

      assert real_printer.forward(job, host: "127.0.0.1", port: port)
      assert_equal ZPL, received.pop
      assert_equal "forwarded", db.find_job(job.uuid)["forward_status"]
    ensure
      server&.close
      thread&.join(2)
    end
  end

  def test_forward_connection_error
    with_tmpdir do |dir|
      _config, db, storage, _renderer, real_printer = build_context(
        dir,
        "real_printer" => { "enabled" => true, "connect_timeout_seconds" => 1 }
      )
      job = storage.create_job(ZPL.b, source_ip: "127.0.0.1", source_port: 12345)

      refute real_printer.forward(job, host: "127.0.0.1", port: 1)
      updated = db.find_job(job.uuid)
      assert_equal "failed", updated["forward_status"]
      refute_empty updated["forward_error_message"]
    end
  end
end
