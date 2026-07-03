# frozen_string_literal: true

require "sqlite3"
require "thread"
require "time"

module ZplCatcher
  class Database
    attr_reader :path

    def initialize(path)
      @path = path
      @mutex = Mutex.new
      @connection = SQLite3::Database.new(path)
      @connection.results_as_hash = true
      @connection.busy_timeout = 5000
    end

    def migrate!
      synchronize do
        @connection.execute <<~SQL
          CREATE TABLE IF NOT EXISTS print_jobs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            uuid TEXT NOT NULL UNIQUE,
            source_ip TEXT,
            source_port INTEGER,
            received_at TEXT NOT NULL,
            zpl_path TEXT NOT NULL,
            png_path TEXT,
            pdf_path TEXT,
            bytes_count INTEGER NOT NULL,
            status TEXT NOT NULL,
            render_status TEXT NOT NULL,
            error_message TEXT,
            label_width TEXT,
            label_height TEXT,
            label_unit TEXT,
            dpmm TEXT,
            dpi INTEGER,
            forward_status TEXT NOT NULL,
            forwarded_to_host TEXT,
            forwarded_to_port INTEGER,
            forwarded_at TEXT,
            forward_error_message TEXT,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        SQL
        add_column_unless_exists("print_jobs", "label_unit", "TEXT")
        @connection.execute("CREATE INDEX IF NOT EXISTS index_print_jobs_uuid ON print_jobs (uuid)")
        @connection.execute("CREATE INDEX IF NOT EXISTS index_print_jobs_received_at ON print_jobs (received_at)")
      end
    end

    def create_job(attrs)
      now = iso_time
      attrs = stringify_keys(attrs).merge(
        "created_at" => now,
        "updated_at" => now
      )
      columns = attrs.keys
      placeholders = (["?"] * columns.length).join(", ")
      synchronize do
        @connection.execute(
          "INSERT INTO print_jobs (#{columns.join(", ")}) VALUES (#{placeholders})",
          attrs.values
        )
      end
      find_job(attrs.fetch("uuid"))
    end

    def update_job(uuid, attrs)
      attrs = stringify_keys(attrs).merge("updated_at" => iso_time)
      assignments = attrs.keys.map { |key| "#{key} = ?" }.join(", ")
      synchronize do
        @connection.execute("UPDATE print_jobs SET #{assignments} WHERE uuid = ?", attrs.values + [uuid])
      end
      find_job(uuid)
    end

    def find_job(uuid)
      row = synchronize { @connection.get_first_row("SELECT * FROM print_jobs WHERE uuid = ?", uuid) }
      row && PrintJob.new(row)
    end

    def list_jobs(limit: 50)
      rows = synchronize do
        @connection.execute(
          "SELECT * FROM print_jobs ORDER BY datetime(received_at) DESC, id DESC LIMIT ?",
          limit.to_i
        )
      end
      rows.map { |row| PrintJob.new(row) }
    end

    def all_jobs_ordered
      rows = synchronize { @connection.execute("SELECT * FROM print_jobs ORDER BY datetime(received_at) DESC, id DESC") }
      rows.map { |row| PrintJob.new(row) }
    end

    def delete_job(uuid)
      synchronize { @connection.execute("DELETE FROM print_jobs WHERE uuid = ?", uuid) }
    end

    def close
      synchronize { @connection.close unless @connection.closed? }
    end

    private

    def synchronize(&block)
      @mutex.synchronize(&block)
    end

    def iso_time
      Time.now.utc.iso8601
    end

    def stringify_keys(hash)
      hash.each_with_object({}) { |(key, value), out| out[key.to_s] = value }
    end

    def add_column_unless_exists(table, column, definition)
      columns = @connection.execute("PRAGMA table_info(#{table})").map { |row| row["name"] }
      return if columns.include?(column)

      @connection.execute("ALTER TABLE #{table} ADD COLUMN #{column} #{definition}")
    end
  end
end
