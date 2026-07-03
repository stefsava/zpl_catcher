# frozen_string_literal: true

require_relative "test_helper"

class RetentionTest < Minitest::Test
  include TestSupport

  def test_cleanup_removes_jobs_over_max_jobs
    with_tmpdir do |dir|
      _config, db, storage, _renderer, _real_printer, retention = build_context(
        dir,
        "renderer" => { "enabled" => false },
        "retention" => { "max_jobs" => 1, "max_age_days" => 0 }
      )
      first = storage.create_job("^XA^FDFirst^FS^XZ".b, source_ip: "test", source_port: 0)
      sleep 0.01
      second = storage.create_job("^XA^FDSecond^FS^XZ".b, source_ip: "test", source_port: 0)

      assert_equal 1, retention.cleanup!

      assert_nil db.find_job(first.uuid)
      refute File.exist?(first.zpl_path)
      assert db.find_job(second.uuid)
    end
  end
end
