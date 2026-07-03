# frozen_string_literal: true

require "logger"
require "optparse"
require "thread"
require "rackup"
require "time"
require "webrick"

require_relative "../zpl_catcher"

module ZplCatcher
  class CLI
    class MultiIO
      def initialize(*targets)
        @targets = targets
      end

      def write(message)
        @targets.each { |target| target.write(message) }
      end

      def close
        @targets.each { |target| target.close unless target == STDOUT }
      end
    end

    def initialize(argv)
      @argv = argv
    end

    def run
      overrides = parse_options
      configuration = Configuration.load(cli_overrides: overrides)
      logger = build_logger(configuration)
      database = Database.new(configuration.database_path)
      database.migrate!

      storage = Storage.new(configuration, database, logger)
      renderer = Renderer.for(configuration, database, logger)
      real_printer_client = RealPrinterClient.new(configuration, database, logger)
      retention = Retention.new(configuration, database, storage, logger)
      tcp_server = TCPServer.new(configuration, storage, renderer, real_printer_client, logger)

      app = WebApp.configure_app(
        configuration: configuration,
        database: database,
        storage: storage,
        renderer: renderer,
        real_printer_client: real_printer_client,
        retention: retention,
        logger: logger
      )

      retention.start_periodic
      tcp_server.start
      http_thread = start_http(app, configuration)

      logger.info("ZPL Catcher started")
      puts "ZPL Catcher started"
      puts "ZPL listener: #{configuration.dig("server", "zpl_host")}:#{configuration.dig("server", "zpl_port")}"
      puts "Web UI:       http://#{configuration.dig("server", "http_host")}:#{configuration.dig("server", "http_port")}"
      puts "Data dir:     #{display_data_dir(configuration.data_dir)}"

      shutdown = Queue.new
      trap("INT") { shutdown << true }
      trap("TERM") { shutdown << true }
      Thread.new { http_thread.join; shutdown << true }

      shutdown.pop
      logger.info("ZPL Catcher stopping")
      tcp_server.stop
      retention.stop
      database.close
    end

    private

    def parse_options
      overrides = {}
      parser = OptionParser.new do |opts|
        opts.banner = "Usage: zpl_catcher [options]"

        opts.on("--zpl-host HOST", "Bind address for raw ZPL TCP listener") { |value| set(overrides, %w[server zpl_host], value) }
        opts.on("--zpl-port PORT", Integer, "Port for raw ZPL TCP listener") { |value| set(overrides, %w[server zpl_port], value) }
        opts.on("--http-host HOST", "Bind address for web UI") { |value| set(overrides, %w[server http_host], value) }
        opts.on("--http-port PORT", Integer, "Port for web UI") { |value| set(overrides, %w[server http_port], value) }
        opts.on("--data-dir PATH", "Data directory") { |value| overrides["data_dir"] = value }
        opts.on("--config PATH", "Configuration file path") { |value| overrides["config"] = value }
        opts.on("--no-render", "Disable remote rendering") { set(overrides, %w[renderer enabled], false) }
        opts.on("--label-width WIDTH", "Label width in inches") { |value| set(overrides, %w[label width], value) }
        opts.on("--label-height HEIGHT", "Label height in inches") { |value| set(overrides, %w[label height], value) }
        opts.on("--dpi DPI", Integer, "Printer DPI") do |value|
          set(overrides, %w[label dpi], value)
          set(overrides, %w[label dpmm], Configuration.dpmm_for_dpi(value))
        end
        opts.on("--dpmm DPMM", "Labelary printer density, for example 8dpmm") { |value| set(overrides, %w[label dpmm], value) }
        opts.on("--generate-pdf", "Generate PDF previews as well as PNG") { set(overrides, %w[renderer generate_pdf], true) }
        opts.on("--version", "Print version") do
          puts VERSION
          exit
        end
        opts.on("-h", "--help", "Print help") do
          puts opts
          exit
        end
      end
      parser.parse!(@argv)
      overrides
    end

    def set(hash, path, value)
      target = hash
      path[0...-1].each { |key| target = (target[key] ||= {}) }
      target[path[-1]] = value
    end

    def build_logger(configuration)
      file = File.open(configuration.log_path, "a")
      file.sync = true
      logger = Logger.new(MultiIO.new(STDOUT, file))
      logger.level = Logger::INFO
      logger.formatter = proc do |severity, datetime, _progname, message|
        "#{datetime.utc.iso8601} #{severity.downcase} #{message}\n"
      end
      logger
    end

    def start_http(app, configuration)
      Thread.new do
        Rackup::Server.start(
          app: app,
          server: "webrick",
          Host: configuration.dig("server", "http_host"),
          Port: configuration.dig("server", "http_port"),
          AccessLog: [],
          Logger: WEBrick::Log.new(File::NULL)
        )
      end
    end

    def display_data_dir(path)
      home = File.expand_path("~")
      path.start_with?(home) ? path.sub(home, "~") : path
    end
  end
end
