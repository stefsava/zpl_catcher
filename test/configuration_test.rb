# frozen_string_literal: true

require_relative "test_helper"
require "zpl_catcher/cli"

class ConfigurationTest < Minitest::Test
  include TestSupport

  def test_creates_data_dir_and_commented_config_on_first_run
    with_tmpdir do |parent|
      dir = File.join(parent, "data")
      config = ZplCatcher::Configuration.load(cli_overrides: { "data_dir" => dir }, env: {})

      assert Dir.exist?(dir)
      assert Dir.exist?(File.join(dir, "jobs"))
      assert Dir.exist?(File.join(dir, "tmp"))
      assert File.exist?(config.config_path)
      assert_includes File.read(config.config_path), "# ZPL Catcher configuration"
    end
  end

  def test_loads_configuration_file
    with_tmpdir do |dir|
      ZplCatcher::Configuration.bootstrap!(dir)
      path = File.join(dir, "config.yml")
      File.write(path, <<~YAML)
        server:
          zpl_port: 9200
      YAML

      config = ZplCatcher::Configuration.load(cli_overrides: { "data_dir" => dir }, env: {})
      assert_equal 9200, config.dig("server", "zpl_port")
      assert_equal "127.0.0.1", config.dig("server", "http_host")
    end
  end

  def test_environment_overrides_file
    with_tmpdir do |dir|
      config = ZplCatcher::Configuration.load(
        cli_overrides: { "data_dir" => dir },
        env: { "ZPL_CATCHER_ZPL_PORT" => "9300" }
      )
      assert_equal 9300, config.dig("server", "zpl_port")
    end
  end

  def test_cli_overrides_environment
    with_tmpdir do |dir|
      config = ZplCatcher::Configuration.load(
        cli_overrides: { "data_dir" => dir, "server" => { "zpl_port" => 9400 } },
        env: { "ZPL_CATCHER_ZPL_PORT" => "9300" }
      )
      assert_equal 9400, config.dig("server", "zpl_port")
    end
  end

  def test_cli_parser_maps_options
    cli = ZplCatcher::CLI.new(["--zpl-port", "9500", "--no-render", "--dpi", "300"])
    overrides = cli.send(:parse_options)

    assert_equal 9500, overrides.dig("server", "zpl_port")
    assert_equal false, overrides.dig("renderer", "enabled")
    assert_equal "12dpmm", overrides.dig("label", "dpmm")
  end

  def test_normalizes_label_unit_aliases
    assert_equal "mm", ZplCatcher::Configuration.normalize_unit("millimeters")
    assert_equal "cm", ZplCatcher::Configuration.normalize_unit("CM")
    assert_equal "inch", ZplCatcher::Configuration.normalize_unit("in")
    assert_equal "inch", ZplCatcher::Configuration.normalize_unit("unexpected")
  end
end
