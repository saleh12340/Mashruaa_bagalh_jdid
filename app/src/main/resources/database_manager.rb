require 'app_metrics'

class DatabaseManager
  DB_NAME = 'ruboto_android11_test.db'.freeze
  TABLE_NAME = 'test_entries'.freeze
  DB_SCHEMA_VERSION = 1

  def initialize(context_or_adapter)
    @adapter = if context_or_adapter.respond_to?(:execute_sql)
                 context_or_adapter
               else
                 AndroidSqliteAdapter.new(context_or_adapter, DB_NAME)
               end
    ensure_schema!
  end

  def ensure_schema!
    current_version = @adapter.query_scalar('PRAGMA user_version').to_i
    @adapter.execute_sql(<<~SQL)
      CREATE TABLE IF NOT EXISTS #{TABLE_NAME} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_name TEXT NOT NULL,
        saved_at TEXT NOT NULL
      )
    SQL
    if current_version < DB_SCHEMA_VERSION
      @adapter.execute_sql("PRAGMA user_version = #{DB_SCHEMA_VERSION}")
    end
  end

  def insert_entry(raw_name)
    name = raw_name.to_s.strip
    raise ArgumentError, 'الرجاء إدخال اسم صحيح غير فارغ' if name.empty?

    saved_at = Time.now.strftime('%Y-%m-%d %H:%M:%S')
    started = AppMetrics.monotonic_ms
    row_id = @adapter.insert_row(TABLE_NAME, { 'user_name' => name, 'saved_at' => saved_at })
    elapsed = [AppMetrics.monotonic_ms - started, 0].max
    AppMetrics.record_sqlite_write(elapsed)

    {
      id: row_id,
      user_name: name,
      saved_at: saved_at,
      elapsed_ms: elapsed
    }
  end

  def fetch_entries
    started = AppMetrics.monotonic_ms
    rows = @adapter.query_rows(
      "SELECT id, user_name, saved_at FROM #{TABLE_NAME} ORDER BY id DESC"
    )
    elapsed = [AppMetrics.monotonic_ms - started, 0].max
    AppMetrics.record_sqlite_read(elapsed)

    {
      rows: rows,
      elapsed_ms: elapsed
    }
  end

  def count_entries
    @adapter.query_scalar("SELECT COUNT(*) FROM #{TABLE_NAME}").to_i
  end

  def clear_entries
    @adapter.delete_all(TABLE_NAME)
  end

  def close
    @adapter.close if @adapter.respond_to?(:close)
  end

  class AndroidSqliteAdapter
    def initialize(context, db_name)
      @context = context
      @db_name = db_name
    end

    def open_db
      @db ||= @context.openOrCreateDatabase(@db_name, Java::android.content.Context::MODE_PRIVATE, nil)
    end

    def execute_sql(sql)
      open_db.execSQL(sql)
    end

    def insert_row(table, values)
      cv = Java::android.content.ContentValues.new
      values.each { |k, v| cv.put(k.to_s, v.to_s) }
      open_db.insertOrThrow(table, nil, cv)
    end

    def query_rows(sql)
      cursor = open_db.rawQuery(sql, nil)
      rows = []
      begin
        while cursor.moveToNext
          rows << {
            id: cursor.getLong(0),
            user_name: cursor.getString(1),
            saved_at: cursor.getString(2)
          }
        end
      ensure
        cursor.close if cursor
      end
      rows
    end

    def query_scalar(sql)
      cursor = open_db.rawQuery(sql, nil)
      begin
        cursor.moveToFirst ? cursor.getLong(0) : 0
      ensure
        cursor.close if cursor
      end
    end

    def delete_all(table)
      open_db.delete(table, nil, nil)
    end

    def close
      @db.close if @db && @db.isOpen
      @db = nil
    end
  end
end
