# frozen_string_literal: true

require "fileutils"
require "yaml"

module ZplCatcher
  class Configuration
    DEFAULT_DATA_DIR = "~/.zpl_catcher"
    DEFAULTS = {
      "server" => {
        "zpl_host" => "0.0.0.0",
        "zpl_port" => 9100,
        "http_host" => "127.0.0.1",
        "http_port" => 19100,
        "tcp_read_timeout_seconds" => 5,
        "max_job_size_bytes" => 1_048_576
      },
      "label" => {
        "width" => "4",
        "height" => "6",
        "unit" => "inch",
        "dpi" => 203,
        "dpmm" => "8dpmm",
        "default_index" => 0
      },
      "renderer" => {
        "enabled" => true,
        "provider" => "labelary",
        "labelary_base_url" => "http://api.labelary.com",
        "generate_png" => true,
        "generate_pdf" => false,
        "request_timeout_seconds" => 15,
        "retry_count" => 1,
        "cache_enabled" => true
      },
      "retention" => {
        "max_jobs" => 500,
        "max_age_days" => 30,
        "auto_cleanup_enabled" => false
      },
      "security" => {
        "web_auth_enabled" => false,
        "web_username" => "admin",
        "web_password" => ""
      },
      "ui" => {
        "page_size" => 50,
        "show_raw_zpl" => true,
        "auto_refresh_seconds" => 5
      },
      "real_printer" => {
        "enabled" => false,
        "default_host" => "",
        "default_port" => 9100,
        "connect_timeout_seconds" => 5,
        "write_timeout_seconds" => 10,
        "auto_forward_enabled" => false,
        "require_confirmation" => true
      }
    }.freeze

    ENV_MAP = {
      "ZPL_CATCHER_ZPL_HOST" => %w[server zpl_host],
      "ZPL_CATCHER_ZPL_PORT" => %w[server zpl_port],
      "ZPL_CATCHER_HTTP_HOST" => %w[server http_host],
      "ZPL_CATCHER_HTTP_PORT" => %w[server http_port],
      "ZPL_CATCHER_RENDERER_ENABLED" => %w[renderer enabled],
      "ZPL_CATCHER_LABELARY_BASE_URL" => %w[renderer labelary_base_url]
    }.freeze

    INTEGER_PATHS = [
      %w[server zpl_port],
      %w[server http_port],
      %w[server tcp_read_timeout_seconds],
      %w[server max_job_size_bytes],
      %w[label dpi],
      %w[label default_index],
      %w[renderer request_timeout_seconds],
      %w[renderer retry_count],
      %w[retention max_jobs],
      %w[retention max_age_days],
      %w[ui page_size],
      %w[ui auto_refresh_seconds],
      %w[real_printer default_port],
      %w[real_printer connect_timeout_seconds],
      %w[real_printer write_timeout_seconds]
    ].freeze

    BOOLEAN_PATHS = [
      %w[renderer enabled],
      %w[renderer generate_png],
      %w[renderer generate_pdf],
      %w[renderer cache_enabled],
      %w[retention auto_cleanup_enabled],
      %w[security web_auth_enabled],
      %w[ui show_raw_zpl],
      %w[real_printer enabled],
      %w[real_printer auto_forward_enabled],
      %w[real_printer require_confirmation]
    ].freeze

    attr_reader :data, :data_dir, :config_path

    def self.load(cli_overrides: {}, env: ENV)
      raw_cli = stringify_keys(cli_overrides)
      data_dir = raw_cli.delete("data_dir") || env["ZPL_CATCHER_DATA_DIR"] || DEFAULT_DATA_DIR
      data_dir = File.expand_path(data_dir)
      config_path = File.expand_path(raw_cli.delete("config") || File.join(data_dir, "config.yml"))

      bootstrap!(data_dir, config_path)

      file_data = File.exist?(config_path) ? YAML.safe_load_file(config_path, aliases: true) : {}
      merged = deep_merge(DEFAULTS, stringify_keys(file_data || {}))
      merged = deep_merge(merged, env_overrides(env))
      merged = deep_merge(merged, raw_cli)
      normalize!(merged)

      new(merged, data_dir, config_path)
    end

    def self.bootstrap!(data_dir, config_path = nil)
      FileUtils.mkdir_p(data_dir)
      FileUtils.mkdir_p(File.join(data_dir, "jobs"))
      FileUtils.mkdir_p(File.join(data_dir, "tmp"))
      config_path ||= File.join(data_dir, "config.yml")
      write_default_config(config_path) unless File.exist?(config_path)
    end

    def self.write_default_config(path)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, commented_yaml(DEFAULTS))
    end

    def self.commented_yaml(data)
      <<~YAML
        # ZPL Catcher configuration
        # This file was generated automatically on first run.
        #
        # zpl_port receives raw ZPL over TCP, similar to a Zebra network printer.
        # http_port exposes the browser dashboard.
        #
        # Changes to zpl_host, zpl_port, http_host and http_port require process restart.

        server:
          zpl_host: "#{data.dig("server", "zpl_host")}"
          zpl_port: #{data.dig("server", "zpl_port")}
          http_host: "#{data.dig("server", "http_host")}"
          http_port: #{data.dig("server", "http_port")}
          tcp_read_timeout_seconds: #{data.dig("server", "tcp_read_timeout_seconds")}
          max_job_size_bytes: #{data.dig("server", "max_job_size_bytes")}

        label:
          # Labelary dimensions are expressed in inches in this first version.
          width: "#{data.dig("label", "width")}"
          height: "#{data.dig("label", "height")}"
          unit: "#{data.dig("label", "unit")}"
          dpi: #{data.dig("label", "dpi")}
          dpmm: "#{data.dig("label", "dpmm")}"
          default_index: #{data.dig("label", "default_index")}

        renderer:
          # If enabled, ZPL is sent to Labelary API for rendering.
          # Disable this if labels may contain sensitive data or if offline usage is required.
          enabled: #{data.dig("renderer", "enabled")}
          provider: "#{data.dig("renderer", "provider")}"
          labelary_base_url: "#{data.dig("renderer", "labelary_base_url")}"
          generate_png: #{data.dig("renderer", "generate_png")}
          generate_pdf: #{data.dig("renderer", "generate_pdf")}
          request_timeout_seconds: #{data.dig("renderer", "request_timeout_seconds")}
          retry_count: #{data.dig("renderer", "retry_count")}
          cache_enabled: #{data.dig("renderer", "cache_enabled")}

        retention:
          max_jobs: #{data.dig("retention", "max_jobs")}
          max_age_days: #{data.dig("retention", "max_age_days")}
          auto_cleanup_enabled: #{data.dig("retention", "auto_cleanup_enabled")}

        security:
          web_auth_enabled: #{data.dig("security", "web_auth_enabled")}
          web_username: "#{data.dig("security", "web_username")}"
          web_password: "#{data.dig("security", "web_password")}"

        ui:
          page_size: #{data.dig("ui", "page_size")}
          show_raw_zpl: #{data.dig("ui", "show_raw_zpl")}
          auto_refresh_seconds: #{data.dig("ui", "auto_refresh_seconds")}

        real_printer:
          # Advanced feature. Disabled by default.
          enabled: #{data.dig("real_printer", "enabled")}
          default_host: "#{data.dig("real_printer", "default_host")}"
          default_port: #{data.dig("real_printer", "default_port")}
          connect_timeout_seconds: #{data.dig("real_printer", "connect_timeout_seconds")}
          write_timeout_seconds: #{data.dig("real_printer", "write_timeout_seconds")}
          auto_forward_enabled: #{data.dig("real_printer", "auto_forward_enabled")}
          require_confirmation: #{data.dig("real_printer", "require_confirmation")}
      YAML
    end

    def self.env_overrides(env)
      ENV_MAP.each_with_object({}) do |(name, path), out|
        next unless env.key?(name)

        set_path(out, path, env.fetch(name))
      end
    end

    def self.stringify_keys(value)
      case value
      when Hash
        value.each_with_object({}) { |(key, val), out| out[key.to_s] = stringify_keys(val) }
      else
        value
      end
    end

    def self.deep_merge(left, right)
      left.merge(right) do |_key, old_val, new_val|
        old_val.is_a?(Hash) && new_val.is_a?(Hash) ? deep_merge(old_val, new_val) : new_val
      end
    end

    def self.set_path(hash, path, value)
      target = hash
      path[0...-1].each { |key| target = (target[key] ||= {}) }
      target[path[-1]] = value
    end

    def self.normalize!(data)
      INTEGER_PATHS.each do |path|
        value = data.dig(*path)
        set_path(data, path, value.to_i) unless value.nil? || value == ""
      end
      BOOLEAN_PATHS.each do |path|
        value = data.dig(*path)
        set_path(data, path, parse_bool(value)) unless value.nil?
      end
      data["label"]["unit"] = normalize_unit(data.dig("label", "unit"))
      data["label"]["dpmm"] = dpmm_for_dpi(data["label"]["dpi"]) if data["label"]["dpmm"].to_s.strip.empty?
      data
    end

    def self.parse_bool(value)
      return value if value == true || value == false

      %w[1 true yes on enabled].include?(value.to_s.strip.downcase)
    end

    def self.dpmm_for_dpi(dpi)
      case dpi.to_i
      when 203 then "8dpmm"
      when 300 then "12dpmm"
      when 600 then "24dpmm"
      else
        "#{(dpi.to_f / 25.4).round}dpmm"
      end
    end

    def self.normalize_unit(unit)
      case unit.to_s.strip.downcase
      when "mm", "millimeter", "millimeters" then "mm"
      when "cm", "centimeter", "centimeters" then "cm"
      when "in", "inch", "inches", "" then "inch"
      else
        "inch"
      end
    end

    def initialize(data, data_dir, config_path)
      @data = data
      @data_dir = data_dir
      @config_path = config_path
    end

    def [](key)
      data.fetch(key.to_s)
    end

    def dig(*keys)
      data.dig(*keys.map(&:to_s))
    end

    def database_path
      File.join(data_dir, "zpl_catcher.sqlite3")
    end

    def log_path
      File.join(data_dir, "zpl_catcher.log")
    end

    def jobs_dir
      File.join(data_dir, "jobs")
    end

    def tmp_dir
      File.join(data_dir, "tmp")
    end

    def save!
      File.write(config_path, self.class.commented_yaml(data))
    end
  end
end
