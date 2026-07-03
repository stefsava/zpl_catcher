# frozen_string_literal: true

require "json"
require "rack/auth/basic"
require "sinatra/base"
require "timeout"
require_relative "version"

module ZplCatcher
  class WebApp < Sinatra::Base
    set :root, File.expand_path("../..", __dir__)
    set :views, File.expand_path("../../views", __dir__)
    set :public_folder, File.expand_path("../../public", __dir__)
    set :show_exceptions, false
    set :protection, except: :host_authorization
    set :host_authorization, permitted_hosts: []

    class << self
      attr_accessor :configuration, :database, :storage, :renderer,
                    :real_printer_client, :retention, :app_logger

      def configure_app(configuration:, database:, storage:, renderer:, real_printer_client:, retention:, logger:)
        self.configuration = configuration
        self.database = database
        self.storage = storage
        self.renderer = renderer
        self.real_printer_client = real_printer_client
        self.retention = retention
        self.app_logger = logger
        self
      end
    end

    helpers do
      def configuration = self.class.configuration
      def database = self.class.database
      def storage = self.class.storage
      def renderer = self.class.renderer
      def real_printer_client = self.class.real_printer_client
      def retention = self.class.retention
      def app_logger = self.class.app_logger

      def h(value)
        Rack::Utils.escape_html(value.to_s)
      end

      def protected!
        return unless configuration.dig("security", "web_auth_enabled")

        @auth ||= Rack::Auth::Basic::Request.new(request.env)
        username = configuration.dig("security", "web_username")
        password = configuration.dig("security", "web_password")
        return if @auth.provided? && @auth.basic? && @auth.credentials == [username, password]

        response["WWW-Authenticate"] = %(Basic realm="ZPL Catcher")
        halt 401, "Authentication required\n"
      end

      def find_job!(uuid)
        database.find_job(uuid) || halt(404, "Job not found")
      end

      def ensure_real_printer_enabled!
        return if configuration.dig("real_printer", "enabled")

        halt 403, "Real printer forwarding is disabled"
      end

      def json_response(payload, status_code = 200)
        content_type :json
        status status_code
        JSON.generate(payload)
      end

      def parse_json_payload
        body = request.body.read
        return {} if body.empty?

        JSON.parse(body)
      rescue JSON::ParserError
        halt json_response({ error: "Invalid JSON payload" }, 400)
      end

      def validate_job_bytes!(bytes)
        halt 400, "ZPL is required" if bytes.empty?

        max_size = configuration.dig("server", "max_job_size_bytes").to_i
        return if max_size <= 0 || bytes.bytesize <= max_size

        halt 413, "ZPL exceeds max_job_size_bytes=#{max_size}"
      end

      def form_value(path)
        configuration.dig(*path.split("."))
      end

      def checkbox_checked?(path)
        form_value(path) ? "checked" : ""
      end

      def update_config_from_params
        old_server = configuration["server"].slice("zpl_host", "zpl_port", "http_host", "http_port")
        scalar_paths.each do |path|
          value = params[path]
          next if value.nil?

          self.class.configuration.class.set_path(configuration.data, path.split("."), value)
        end

        boolean_paths.each do |path|
          self.class.configuration.class.set_path(configuration.data, path.split("."), params.key?(path))
        end

        if params["label.manual_dpmm"] != "1"
          self.class.configuration.class.set_path(
            configuration.data,
            %w[label dpmm],
            self.class.configuration.class.dpmm_for_dpi(configuration.dig("label", "dpi"))
          )
        end

        self.class.configuration.class.normalize!(configuration.data)
        configuration.save!

        new_server = configuration["server"].slice("zpl_host", "zpl_port", "http_host", "http_port")
        old_server != new_server
      end

      def scalar_paths
        %w[
          server.zpl_host server.zpl_port server.http_host server.http_port
          label.width label.height label.unit label.dpi label.dpmm
          renderer.labelary_base_url renderer.request_timeout_seconds renderer.retry_count
          retention.max_jobs retention.max_age_days
          ui.page_size
          security.web_username security.web_password
          real_printer.default_host real_printer.default_port
        ]
      end

      def boolean_paths
        %w[
          renderer.enabled renderer.generate_png renderer.generate_pdf renderer.cache_enabled
          retention.auto_cleanup_enabled security.web_auth_enabled
          ui.show_raw_zpl
          real_printer.enabled real_printer.auto_forward_enabled real_printer.require_confirmation
        ]
      end
    end

    before do
      protected!
    end

    get "/" do
      @jobs = database.list_jobs(limit: configuration.dig("ui", "page_size"))
      erb :index
    end

    get "/dashboard/jobs" do
      @jobs = database.list_jobs(limit: configuration.dig("ui", "page_size"))
      erb :_jobs_table, layout: false
    end

    get "/events" do
      content_type "text/event-stream"
      headers \
        "Cache-Control" => "no-cache",
        "Connection" => "keep-alive",
        "X-Accel-Buffering" => "no"

      queue = EventBus.subscribe
      body Enumerator.new { |stream| stream_events(stream, queue) }
    end

    get "/jobs/:uuid" do
      @job = find_job!(params[:uuid])
      erb :job
    end

    get "/jobs/:uuid/zpl" do
      job = find_job!(params[:uuid])
      send_file job.zpl_path, filename: "#{job.uuid}.zpl", type: "application/octet-stream"
    end

    get "/jobs/:uuid/preview.png" do
      job = find_job!(params[:uuid])
      halt 404 unless job.png?

      send_file job.png_path, filename: "#{job.uuid}.png", type: "image/png"
    end

    get "/jobs/:uuid/preview.pdf" do
      job = find_job!(params[:uuid])
      halt 404 unless job.pdf?

      send_file job.pdf_path, filename: "#{job.uuid}.pdf", type: "application/pdf"
    end

    post "/jobs/:uuid/render" do
      job = find_job!(params[:uuid])
      renderer.render(job)
      redirect "/jobs/#{job.uuid}"
    end

    post "/jobs/:uuid/delete" do
      job = find_job!(params[:uuid])
      storage.delete_job(job)
      redirect "/"
    end

    post "/jobs/:uuid/forward" do
      ensure_real_printer_enabled!
      job = find_job!(params[:uuid])
      host = params["printer_host"] || configuration.dig("real_printer", "default_host")
      port = (params["printer_port"] || configuration.dig("real_printer", "default_port")).to_i
      real_printer_client.forward(job, host: host, port: port)

      if params["remember_default"] == "1"
        self.class.configuration.class.set_path(configuration.data, %w[real_printer default_host], host)
        self.class.configuration.class.set_path(configuration.data, %w[real_printer default_port], port)
        configuration.save!
      end

      redirect "/jobs/#{job.uuid}"
    end

    get "/settings" do
      @saved = params["saved"] == "1"
      @restart_required = params["restart"] == "1"
      erb :settings
    end

    post "/settings" do
      restart_required = update_config_from_params
      redirect "/settings?saved=1#{restart_required ? "&restart=1" : ""}"
    end

    post "/cleanup" do
      retention.cleanup!
      redirect "/"
    end

    get "/logs" do
      @lines = if File.exist?(configuration.log_path)
                 File.readlines(configuration.log_path, chomp: true).last(300)
               else
                 []
               end
      erb :logs
    end

    get "/test" do
      erb :test
    end

    post "/test" do
      zpl = params["zpl"].to_s
      bytes = zpl.b
      validate_job_bytes!(bytes)

      job = storage.create_job(bytes, source_ip: "test", source_port: 0)
      renderer.render(job)
      redirect "/jobs/#{job.uuid}"
    end

    get "/healthz" do
      json_response({ ok: true, version: VERSION })
    end

    get "/api/version" do
      json_response({ version: VERSION })
    end

    get "/api/jobs" do
      json_response(database.list_jobs(limit: configuration.dig("ui", "page_size")).map(&:to_h))
    end

    get "/api/jobs/:uuid" do
      json_response(find_job!(params[:uuid]).to_h)
    end

    post "/api/jobs/:uuid/render" do
      job = find_job!(params[:uuid])
      result = renderer.render(job)
      json_response({ success: result.success?, error_message: result.error_message })
    end

    post "/api/jobs/:uuid/forward" do
      ensure_real_printer_enabled!
      job = find_job!(params[:uuid])
      payload = parse_json_payload
      ok = real_printer_client.forward(
        job,
        host: payload["host"] || params["host"] || configuration.dig("real_printer", "default_host"),
        port: payload["port"] || params["port"] || configuration.dig("real_printer", "default_port")
      )
      json_response({ success: ok })
    end

    delete "/api/jobs/:uuid" do
      job = find_job!(params[:uuid])
      storage.delete_job(job)
      json_response({ deleted: true })
    end

    get "/api/settings" do
      json_response(configuration.data)
    end

    error do
      app_logger&.error("web error #{env["sinatra.error"].class}: #{env["sinatra.error"].message}")
      "Internal server error"
    end

    private

    def stream_events(stream, queue)
      write_sse(stream, type: "ready", data: {}, at: Time.now.utc.iso8601)
      loop do
        event = next_event(queue)
        write_sse(stream, event)
      end
    rescue IOError, Errno::EPIPE
      nil
    ensure
      EventBus.unsubscribe(queue)
    end

    def next_event(queue)
      Timeout.timeout(15) { queue.pop }
    rescue Timeout::Error
      { type: "heartbeat", data: {}, at: Time.now.utc.iso8601 }
    end

    def write_sse(stream, event)
      stream << "data: #{JSON.generate(event)}\n\n"
    end
  end
end
