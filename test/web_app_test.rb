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
    assert_includes last_response.body, "/dashboard.js"
    assert_includes last_response.body, "jobs-table"
  end

  def test_dashboard_jobs_fragment
    get "/dashboard/jobs"

    assert last_response.ok?
    assert_includes last_response.body, @job.uuid
    assert_includes last_response.body, 'id="jobs-table"'
    refute_includes last_response.body, "<!doctype html>"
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

  def test_healthz_and_version_api
    get "/healthz"

    assert last_response.ok?
    assert_includes last_response.body, ZplCatcher::VERSION

    get "/api/version"
    assert last_response.ok?
    assert_includes last_response.body, ZplCatcher::VERSION
  end

  def test_forward_api_rejects_when_real_printer_is_disabled
    post "/api/jobs/#{@job.uuid}/forward", JSON.generate(host: "127.0.0.1", port: 9100), "CONTENT_TYPE" => "application/json"

    assert_equal 403, last_response.status
  end

  def test_invalid_forward_json_returns_bad_request_when_forwarding_enabled
    @config.data["real_printer"]["enabled"] = true

    post "/api/jobs/#{@job.uuid}/forward", "{bad json", "CONTENT_TYPE" => "application/json"

    assert_equal 400, last_response.status
    assert_includes last_response.body, "Invalid JSON"
  end

  def test_test_job_rejects_oversized_payload
    @config.data["server"]["max_job_size_bytes"] = 3

    post "/test", zpl: "1234"

    assert_equal 413, last_response.status
  end

  def test_basic_auth_protects_pages
    @config.data["security"]["web_auth_enabled"] = true
    @config.data["security"]["web_username"] = "admin"
    @config.data["security"]["web_password"] = "secret"

    get "/"
    assert_equal 401, last_response.status

    authorize "admin", "secret"
    get "/"
    assert last_response.ok?
  end

  def test_settings_updates_extended_fields
    post "/settings", {
      "server.zpl_host" => @config.dig("server", "zpl_host"),
      "server.zpl_port" => @config.dig("server", "zpl_port"),
      "server.http_host" => @config.dig("server", "http_host"),
      "server.http_port" => @config.dig("server", "http_port"),
      "label.width" => "4",
      "label.height" => "6",
      "label.unit" => "inch",
      "label.dpi" => "300",
      "renderer.labelary_base_url" => "http://api.labelary.com",
      "renderer.request_timeout_seconds" => "9",
      "renderer.retry_count" => "2",
      "renderer.enabled" => "on",
      "renderer.generate_png" => "on",
      "renderer.cache_enabled" => "on",
      "retention.max_jobs" => "25",
      "retention.max_age_days" => "7",
      "ui.page_size" => "10",
      "security.web_username" => "admin",
      "security.web_password" => "",
      "real_printer.default_host" => "",
      "real_printer.default_port" => "9100",
      "real_printer.require_confirmation" => "on"
    }

    assert_equal 302, last_response.status
    assert_equal 9, @config.dig("renderer", "request_timeout_seconds")
    assert_equal 2, @config.dig("renderer", "retry_count")
    assert_equal 10, @config.dig("ui", "page_size")
    assert_equal false, @config.dig("ui", "show_raw_zpl")
    assert_includes File.read(@config.config_path), "request_timeout_seconds: 9"
  end

  def test_settings_renders_unit_select
    get "/settings"

    assert last_response.ok?
    assert_includes last_response.body, '<select name="label.unit">'
    assert_includes last_response.body, 'value="mm"'
  end

  def test_dashboard_does_not_auto_refresh
    get "/"

    assert last_response.ok?
    refute_includes last_response.body, "http-equiv=\"refresh\""
  end
end
