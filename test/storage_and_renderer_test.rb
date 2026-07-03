# frozen_string_literal: true

require_relative "test_helper"

class StorageAndRendererTest < Minitest::Test
  include TestSupport

  ZPL = "^XA^FO50,50^ADN,36,20^FDTest Label^FS^XZ"

  def test_creates_job_and_saves_zpl
    with_tmpdir do |dir|
      config, db, storage = build_context(dir, "renderer" => { "enabled" => false })
      job = storage.create_job(ZPL.b, source_ip: "127.0.0.1", source_port: 12345)

      assert_match(/[0-9a-f-]{36}/, job.uuid)
      assert File.exist?(job.zpl_path)
      assert_equal ZPL, File.binread(job.zpl_path)
      assert_equal 1, db.list_jobs.length
      assert_equal config.dig("label", "dpmm"), job["dpmm"]
      assert_equal "inch", job["label_unit"]
    end
  end

  def test_renderer_disabled_marks_job_disabled
    with_tmpdir do |dir|
      _config, db, storage, renderer = build_context(dir, "renderer" => { "enabled" => false })
      job = storage.create_job(ZPL.b, source_ip: "127.0.0.1", source_port: 12345)

      result = renderer.render(job)
      updated = db.find_job(job.uuid)

      assert result.success?
      assert_equal "disabled", updated["render_status"]
    end
  end

  def test_labelary_url_construction
    with_tmpdir do |dir|
      config, db, storage = build_context(dir, "renderer" => { "labelary_base_url" => "http://example.test/" })
      job = storage.create_job(ZPL.b, source_ip: "127.0.0.1", source_port: 12345)
      renderer = ZplCatcher::Renderers::LabelaryRenderer.new(config, db, silent_logger)

      assert_equal "http://example.test/v1/printers/8dpmm/labels/4x6/0/", renderer.build_url(job)
    end
  end

  def test_labelary_url_converts_millimeters_to_inches
    with_tmpdir do |dir|
      config, db, storage = build_context(
        dir,
        "label" => { "width" => "55", "height" => "25", "unit" => "mm" },
        "renderer" => { "labelary_base_url" => "http://example.test/" }
      )
      job = storage.create_job(ZPL.b, source_ip: "127.0.0.1", source_port: 12345)
      renderer = ZplCatcher::Renderers::LabelaryRenderer.new(config, db, silent_logger)

      assert_equal "mm", job["label_unit"]
      assert_equal "http://example.test/v1/printers/8dpmm/labels/2.1654x0.9843/0/", renderer.build_url(job)
    end
  end

  def test_labelary_url_uses_current_unit_for_legacy_jobs_without_unit
    with_tmpdir do |dir|
      config, db, storage = build_context(
        dir,
        "label" => { "width" => "55", "height" => "25", "unit" => "mm" },
        "renderer" => { "labelary_base_url" => "http://example.test/" }
      )
      job = storage.create_job(ZPL.b, source_ip: "127.0.0.1", source_port: 12345)
      db.update_job(job.uuid, label_unit: nil)
      legacy_job = db.find_job(job.uuid)
      renderer = ZplCatcher::Renderers::LabelaryRenderer.new(config, db, silent_logger)

      assert_equal "http://example.test/v1/printers/8dpmm/labels/2.1654x0.9843/0/", renderer.build_url(legacy_job)
    end
  end

  def test_rendering_error_is_persisted
    with_tmpdir do |dir|
      config, db, storage = build_context(
        dir,
        "renderer" => {
          "enabled" => true,
          "labelary_base_url" => "http://127.0.0.1:1",
          "request_timeout_seconds" => 1,
          "retry_count" => 0
        }
      )
      job = storage.create_job(ZPL.b, source_ip: "127.0.0.1", source_port: 12345)
      renderer = ZplCatcher::Renderers::LabelaryRenderer.new(config, db, silent_logger)

      result = renderer.render(job)
      updated = db.find_job(job.uuid)

      refute result.success?
      assert_equal "render_failed", updated["status"]
      assert_equal "failed", updated["render_status"]
      refute_empty updated["error_message"]
    end
  end
end
