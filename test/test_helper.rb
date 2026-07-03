# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)

require "minitest/autorun"
require "rack/test"
require "tmpdir"
require "logger"
require "fileutils"

require "zpl_catcher"

module TestSupport
  def with_tmpdir
    Dir.mktmpdir("zpl_catcher_test") { |dir| yield dir }
  end

  def silent_logger
    Logger.new(IO::NULL)
  end

  def build_context(dir, overrides = {})
    config = ZplCatcher::Configuration.load(
      cli_overrides: { "data_dir" => dir }.merge(overrides),
      env: {}
    )
    db = ZplCatcher::Database.new(config.database_path)
    db.migrate!
    logger = silent_logger
    storage = ZplCatcher::Storage.new(config, db, logger)
    renderer = ZplCatcher::Renderer.for(config, db, logger)
    real_printer = ZplCatcher::RealPrinterClient.new(config, db, logger)
    retention = ZplCatcher::Retention.new(config, db, storage, logger)
    [config, db, storage, renderer, real_printer, retention, logger]
  end
end
