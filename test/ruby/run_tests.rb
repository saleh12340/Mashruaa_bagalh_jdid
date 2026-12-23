# Pure Ruby verification suite runnable via JRuby without an Android device.
$LOAD_PATH.unshift(File.expand_path('../../app/src/main/resources', __dir__))

require 'app_metrics'
require 'ruby_runtime_probe'
require 'database_manager'

class InMemorySqliteTestAdapter
  def initialize
    @rows = []
    @next_id = 1
    @schema_created = false
    @user_version = 0
  end

  attr_reader :schema_created, :user_version

  def execute_sql(sql)
    @schema_created = true if sql.include?('CREATE TABLE')
    if sql =~ /PRAGMA\s+user_version\s*=\s*(\d+)/i
      @user_version = Regexp.last_match(1).to_i
    end
  end

  def insert_row(_table, values)
    id = @next_id
    @next_id += 1
    @rows << {
      id: id,
      user_name: values['user_name'],
      saved_at: values['saved_at']
    }
    id
  end

  def query_rows(_sql)
    @rows.reverse.map(&:dup)
  end

  def query_scalar(sql)
    return @user_version if sql.include?('PRAGMA user_version')

    @rows.size
  end

  def delete_all(_table)
    @rows.clear
  end
end

def assert_true(condition, message)
  raise "Assertion failed: #{message}" unless condition
end

AppMetrics.reset_for_test!
AppMetrics.mark_jruby_ready!
AppMetrics.mark_first_screen_ready!(42.5)
snap = AppMetrics.snapshot
assert_true(snap[:first_screen_ms] == 42.5, 'first_screen_ms should be recorded')
assert_true(AppMetrics.format_ms(nil) == 'غير مقاس بعد', 'nil metric formats cleanly in Arabic')

adapter = InMemorySqliteTestAdapter.new
db = DatabaseManager.new(adapter)
assert_true(adapter.schema_created, 'SQLite schema must be created on init')
assert_true(adapter.user_version == 1, 'SQLite schema version must be recorded in PRAGMA user_version')

begin
  db.insert_entry('   ')
  raise 'Expected ArgumentError for blank name'
rescue ArgumentError => e
  assert_true(e.message.include?('اسم'), 'Blank name raises Arabic ArgumentError')
end

first = db.insert_entry('أحمد العزي')
second = db.insert_entry('سارة القحطاني')
assert_true(first[:id] == 1 && second[:id] == 2, 'Auto-increment IDs increment sequentially')
assert_true(db.count_entries == 2, 'Row count should equal 2')

fetched = db.fetch_entries[:rows]
assert_true(fetched.size == 2, 'Fetched rows should contain 2 entries')
assert_true(fetched[0][:user_name] == 'سارة القحطاني', 'Latest saved row appears first')

probe = RubyRuntimeProbe.run_all(db_count: db.count_entries)
assert_true(probe[:passed] == probe[:total] && probe[:total] >= 4, 'All runtime probe checks pass')

db.clear_entries
assert_true(db.count_entries == 0, 'clear_entries empties the table')

puts "RUBY_TESTS_OK: #{probe[:passed]}/#{probe[:total]} checks passed, SQLite round-trip verified."
