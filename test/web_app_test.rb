# frozen_string_literal: true

require_relative "test_helper"

class WebAppTest < Minitest::Test
  include Rack::Test::Methods
  include TestSupport

  ZPL = "^XA^FO50,50^ADN,36,20^FDTest Label^FS^XZ"

  def setup
    @tmpdir = Dir.mktmpdir("zpl_catcher_web_test")
    @config, @db, @storage, @renderer, @real_printer, @retention, @logger =
      build_context(@tmpdir, "renderer" => { "enabled" => false })
    @job = @storage.create_job(ZPL.b, source_ip: "127.0.0.1", source_port: 12345)
  end

  def teardown
    FileUtils.rm_rf(@tmpdir)
  end

  def app
    ZplCatcher::WebApp.configure_app(
      configuration: @config,
      database: @db,
      storage: @storage,
      renderer: @renderer,
      real_printer_client: @real_printer,
      retention: @retention,
      logger: @logger
    )
  end

  def test_dashboard_page
    get "/"

    assert last_response.ok?
    assert_includes last_response.body, @job.uuid
    assert_includes last_response.body, "Print jobs"
  end

  def test_job_detail_page
    get "/jobs/#{@job.uuid}"

    assert last_response.ok?
    assert_includes last_response.body, "Raw ZPL"
    assert_includes last_response.body, "Test Label"
  end

  def test_delete_job_api
    delete "/api/jobs/#{@job.uuid}"

    assert last_response.ok?
    assert_nil @db.find_job(@job.uuid)
    refute File.exist?(@job.zpl_path)
  end
end
