# frozen_string_literal: true

require "sqlite3"
require_relative "test_helper"

class DatabaseTest < Minitest::Test
  include TestSupport

  def test_migrate_adds_label_unit_to_existing_database
    with_tmpdir do |dir|
      path = File.join(dir, "zpl_catcher.sqlite3")
      sqlite = SQLite3::Database.new(path)
      sqlite.execute <<~SQL
        CREATE TABLE print_jobs (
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
      sqlite.close

      db = ZplCatcher::Database.new(path)
      db.migrate!
      columns = SQLite3::Database.new(path).execute("PRAGMA table_info(print_jobs)").map { |row| row[1] }

      assert_includes columns, "label_unit"
    end
  end
end
