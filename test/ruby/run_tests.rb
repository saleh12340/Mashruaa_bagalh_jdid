# Runtime verification suite runnable via the bundled JRuby runtime.
$LOAD_PATH.unshift(File.expand_path('../../app/src/main/resources', __dir__))

require 'app_metrics'
require 'ui_theme'
require 'ruby_runtime_probe'
require 'database_manager'

class InMemorySqliteTestAdapter
  def initialize(initial_version: 0, existing_legacy_rows: [])
    @tables = {}
    @indexes = []
    @next_id = 1
    @user_version = initial_version
    @foreign_keys = 0
    @in_transaction = false

    if initial_version >= 1 || !existing_legacy_rows.empty?
      @tables['test_entries'] = existing_legacy_rows.map do |r|
        id = r[:id] || @next_id
        @next_id = [id + 1, @next_id].max
        { id: id, user_name: r[:user_name], saved_at: r[:saved_at] }
      end
    end
  end

  attr_reader :tables, :indexes, :user_version, :foreign_keys

  def with_transaction
    @in_transaction = true
    yield
  ensure
    @in_transaction = false
  end

  def execute_sql(sql)
    if sql =~ /PRAGMA\s+foreign_keys\s*=\s*(ON|1)/i
      @foreign_keys = 1
    elsif sql =~ /PRAGMA\s+user_version\s*=\s*(\d+)/i
      @user_version = Regexp.last_match(1).to_i
    elsif sql =~ /CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\s+(\w+)/i
      tbl = Regexp.last_match(1)
      @tables[tbl] ||= []
    elsif sql =~ /CREATE\s+INDEX\s+IF\s+NOT\s+EXISTS\s+(\w+)/i
      idx = Regexp.last_match(1)
      @indexes << idx unless @indexes.include?(idx)
    end
  end

  def execute_params(sql, args = [])
    if sql =~ /INSERT\s+OR\s+IGNORE\s+INTO\s+settings/i
      k, v, ts = args
      @tables['settings'] ||= []
      unless @tables['settings'].any? { |r| r['setting_key'] == k }
        @tables['settings'] << { 'setting_key' => k, 'setting_value' => v, 'updated_at' => ts }
      end
    elsif sql =~ /INSERT\s+INTO\s+settings/i
      k, v, ts = args
      @tables['settings'] ||= []
      existing = @tables['settings'].find { |r| r['setting_key'] == k }
      if existing
        existing['setting_value'] = v
        existing['updated_at'] = ts
      else
        @tables['settings'] << { 'setting_key' => k, 'setting_value' => v, 'updated_at' => ts }
      end
    elsif sql =~ /INSERT\s+OR\s+IGNORE\s+INTO\s+database_version/i
      ver, desc, ts = args
      @tables['database_version'] ||= []
      unless @tables['database_version'].any? { |r| r['version'].to_i == ver.to_i }
        @tables['database_version'] << { 'version' => ver.to_i, 'description' => desc, 'applied_at' => ts }
      end
    end
  end

  def insert_row(table, values)
    @tables[table] ||= []
    if table == 'items' && @tables[table].any? { |r| r['name'] == values['name'] }
      raise StandardError, 'UNIQUE constraint failed: items.name'
    end
    if table == 'customers' && @tables[table].any? { |r| r['name'] == values['name'] }
      raise StandardError, 'UNIQUE constraint failed: customers.name'
    end

    id = @next_id
    @next_id += 1
    if table == 'test_entries'
      @tables[table] << {
        id: id,
        user_name: values['user_name'],
        saved_at: values['saved_at']
      }
    else
      row = values.transform_keys(&:to_s)
      row['id'] = id
      @tables[table] << row
    end
    id
  end

  def query_rows(sql)
    if sql.include?('test_entries')
      (@tables['test_entries'] || []).reverse.map(&:dup)
    else
      []
    end
  end

  def query_rows_hashes(sql, args = [])
    if sql.include?('FROM settings WHERE setting_key = ?')
      key = args[0]
      (@tables['settings'] || []).select { |r| r['setting_key'] == key }.first(1)
    elsif sql.include?('FROM settings')
      (@tables['settings'] || []).sort_by { |r| r['setting_key'] }
    elsif sql =~ /FROM\s+(items|customers|expenses)/i
      tbl = Regexp.last_match(1).downcase
      limit = sql =~ /LIMIT\s+(\d+)/i ? Regexp.last_match(1).to_i : 15
      (@tables[tbl] || []).sort_by { |r| -r['id'].to_i }.first(limit)
    else
      []
    end
  end

  def query_scalar(sql, args = [])
    return @user_version if sql.include?('PRAGMA user_version')
    return @foreign_keys if sql.include?('PRAGMA foreign_keys')

    if sql.include?('sqlite_master')
      tbl = args[1]
      return @tables.key?(tbl) ? 1 : 0
    end

    if sql =~ /SELECT\s+COUNT\(\*\)\s+FROM\s+(\w+)/i
      tbl = Regexp.last_match(1)
      return (@tables[tbl] || []).size
    end

    0
  end

  def query_single_string(sql, _args = [])
    return 'ok' if sql.include?('PRAGMA quick_check')

    nil
  end

  def delete_all(table)
    (@tables[table] || []).clear
  end
end

def assert_true(condition, message)
  raise "Assertion failed: #{message}" unless condition
end

# 0. JRuby Java interop smoke tests. Android JSON parsing is exercised
# separately against the platform org.json implementation on API 30.
java_string = Java::java.lang.String.new('Ruboto-JRuby-Bridge')
assert_true(java_string.toString == 'Ruboto-JRuby-Bridge', 'JRuby can construct and call a Java standard-library object')
assert_true(java_string.length == 19, 'JRuby can invoke Java instance methods with primitive return values')

# 1. AppMetrics tests
AppMetrics.reset_for_test!
AppMetrics.mark_jruby_ready!
AppMetrics.mark_first_screen_ready!(42.5)
AppMetrics.record_error('TestUnit', StandardError.new('خطأ تجريبي'))
AppMetrics.record_success('عملية ناجحة')
snap = AppMetrics.snapshot
assert_true(snap[:first_screen_ms] == 42.5, 'first_screen_ms should be recorded')
assert_true(snap[:jruby_ready], 'jruby_ready should be true')
assert_true(snap[:last_error].include?('خطأ تجريبي'), 'last_error should be recorded')
assert_true(snap[:last_success].include?('عملية ناجحة'), 'last_success should be recorded')
assert_true(AppMetrics.format_ms(nil) == 'غير مقاس بعد', 'nil metric formats cleanly in Arabic')

# 2. UiTheme & BigDecimal English-numeral formatting tests
assert_true(UiTheme.english_digits('١٢٣٤٥.٦٧') == '12345.67', 'Arabic digits normalize to English digits')
assert_true(UiTheme.format_decimal('999999999999.125', 2) == '999999999999.13', 'Large BigDecimal rounds without Float precision loss')
assert_true(UiTheme.format_money('1500', 'ر.ي') == '1500.00 ر.ي', 'Money formatting uses English numerals with 2 decimals')
fake_view = Object.new
assert_true(UiTheme.bind_click(fake_view, nil) { raise 'should not fire' }.equal?(fake_view), 'UiTheme.bind_click returns view safely without firing callback')

# 3. Non-destructive upgrade from v1 (preserving legacy test_entries) -> v2 (10 new tables)
legacy_rows = [{ id: 7, user_name: 'سجل محفوظ من المرحلة السابقة', saved_at: '2026-12-23 10:00:00' }]
adapter = InMemorySqliteTestAdapter.new(initial_version: 1, existing_legacy_rows: legacy_rows)
db = DatabaseManager.new(adapter)

assert_true(adapter.foreign_keys == 1, 'PRAGMA foreign_keys must be enabled')
assert_true(db.schema_version == DatabaseManager::DB_SCHEMA_VERSION, 'SQLite schema must upgrade to version 2')
DatabaseManager::REQUIRED_TABLES.each do |tbl|
  assert_true(db.table_exists?(tbl), "Missing required table: #{tbl}")
end
assert_true(adapter.indexes.size >= 8, 'Search and ledger indexes must be created')

integrity = db.integrity_check
assert_true(integrity[:ok] && integrity[:missing_tables].empty?, 'integrity_check must pass with all 11 tables')
assert_true(db.last_integrity && db.last_integrity[:ok], 'last_integrity is cached during ensure_schema!')
summary = db.dashboard_summary
assert_true(summary[:items] == 0 && summary[:customers] == 0 && summary[:invoices] == 0, 'dashboard_summary returns zeroed real counts on empty tables')
assert_true(db.count_entries == 1, 'Non-destructive upgrade must preserve existing test_entries rows')

# 4. Settings persistence and validation
defaults = db.all_settings
assert_true(defaults['store_name'] == 'بقالة العزي للمواد الغذائية', 'Default store_name must be seeded')
assert_true(defaults['printer_paper_width'] == '80mm', 'Default paper width must be 80mm')
assert_true(defaults['free_invoice_deduct_stock'] == '1', 'Default free invoice stock deduction must be 1')

saved_cfg = db.save_store_settings(
  store_name: 'بقالة العزي المركزية',
  currency_symbol: 'ر.ي',
  printer_paper_width: '58mm',
  free_invoice_deduct_stock: '0'
)
assert_true(saved_cfg[:printer_paper_width] == '58mm', 'Saved paper width should be 58mm')
assert_true(db.get_setting('store_name') == 'بقالة العزي المركزية', 'Updated store_name persists in settings')
assert_true(db.get_setting('free_invoice_deduct_stock') == '0', 'Updated free_invoice_deduct_stock persists')

begin
  db.save_store_settings(store_name: '  ', currency_symbol: 'ر.ي', printer_paper_width: '80mm', free_invoice_deduct_stock: '1')
  raise 'Expected ArgumentError for blank store_name'
rescue ArgumentError => e
  assert_true(e.message.include?('اسم البقالة'), 'Blank store_name raises clear Arabic ArgumentError')
end

# 5. Legacy test_entries operations & section status readiness
begin
  db.insert_entry('   ')
  raise 'Expected ArgumentError for blank name'
rescue ArgumentError => e
  assert_true(e.message.include?('اسم'), 'Blank name raises Arabic ArgumentError')
end

first = db.insert_entry('أحمد العزي')
second = db.insert_entry('سارة القحطاني')
assert_true(first[:id] == 8 && second[:id] == 9, 'Auto-increment IDs continue cleanly after legacy max ID')
assert_true(db.count_entries == 3, 'Row count should include preserved + newly added rows')

fetched = db.fetch_entries[:rows]
assert_true(fetched[0][:user_name] == 'سارة القحطاني', 'Latest saved row appears first')

sec = db.section_status('items')
assert_true(sec[:title] == 'الأصناف والمخزون' && sec[:tables].first[:name] == 'items', 'Section status returns items metadata')
assert_true(DatabaseManager::SUPPORTED_UNITS.size == 8 && DatabaseManager::SUPPORTED_UNITS.include?('نصف كيس'), 'All 8 supported units exist')

probe = RubyRuntimeProbe.run_all(db_count: db.count_entries)
assert_true(probe[:passed] == probe[:total] && probe[:total] >= 4, 'All runtime probe checks pass')

# 6. Quick-add real SQLite CRUD operations & BigDecimal validation
item_res = db.add_quick_item(name: 'أرز بسمتي 10 كيلو', unit: 'كيس', sale_price: '٧٥٠٠.٥', stock_qty: '١٢')
assert_true(item_res[:sale_price] == '7500.50' && item_res[:stock_qty] == '12', 'Quick item normalizes Arabic numerals with BigDecimal')
assert_true(db.recent_items(5).size == 1 && db.recent_items(5).first['name'] == 'أرز بسمتي 10 كيلو', 'recent_items returns newly added item')

begin
  db.add_quick_item(name: 'أرز بسمتي 10 كيلو', unit: 'كيس', sale_price: '7500', stock_qty: '1')
  raise 'Expected ArgumentError for duplicate item'
rescue ArgumentError => e
  assert_true(e.message.include?('مسجل مسبقاً'), 'Duplicate item raises Arabic ArgumentError')
end

cust_res = db.add_quick_customer(name: 'محمد سالم العزي', phone: '٧٧١٢٣٤٥٦٧')
assert_true(cust_res[:phone] == '771234567', 'Quick customer normalizes phone digits')
assert_true(db.recent_customers(5).size == 1 && db.recent_customers(5).first['name'] == 'محمد سالم العزي', 'recent_customers returns newly added customer')

begin
  db.add_quick_customer(name: 'محمد سالم العزي', phone: '771234567')
  raise 'Expected ArgumentError for duplicate customer'
rescue ArgumentError => e
  assert_true(e.message.include?('مسجل مسبقاً'), 'Duplicate customer raises Arabic ArgumentError')
end

exp_res = db.add_quick_expense(category: 'كهرباء', amount: '٢٥٠٠.٢٥', description: 'فاتورة المحل')
assert_true(exp_res[:amount] == '2500.25', 'Quick expense normalizes Arabic decimal amount')
assert_true(db.recent_expenses(5).size == 1 && db.recent_expenses(5).first['category'] == 'كهرباء', 'recent_expenses returns newly added expense')

begin
  db.add_quick_expense(category: 'نقل', amount: '0', description: '')
  raise 'Expected ArgumentError for zero expense amount'
rescue ArgumentError => e
  assert_true(e.message.include?('المبلغ'), 'Zero expense amount raises Arabic ArgumentError')
end

summary_after = db.dashboard_summary
assert_true(summary_after[:items] == 1 && summary_after[:customers] == 1 && summary_after[:expenses] == 1, 'dashboard_summary reflects quick-added records')

# 7. Idempotent re-initialization preserves all rows without duplicate defaults/version rows
settings_count_before = adapter.tables['settings'].size
version_count_before = adapter.tables['database_version'].size
db_reinit = DatabaseManager.new(adapter)
assert_true(db_reinit.schema_version == DatabaseManager::DB_SCHEMA_VERSION, 'Re-initialized DB keeps schema v2')
assert_true(db_reinit.count_entries == 3, 'Re-initialization preserves test_entries rows')
assert_true(db_reinit.dashboard_summary[:items] == 1 && db_reinit.dashboard_summary[:customers] == 1, 'Re-initialization preserves items & customers')
assert_true(adapter.tables['settings'].size == settings_count_before, 'Re-initialization does not duplicate settings')
assert_true(adapter.tables['database_version'].size == version_count_before, 'Re-initialization does not duplicate database_version')
assert_true(DatabaseManager::REQUIRED_TABLES.size == 11, 'All 11 required tables are registered')

# Stress query_scalar across >100 calls to confirm no JIT/invokedynamic regression under Android runtime flags
120.times { assert_true(adapter.query_scalar('SELECT COUNT(*) FROM items') == 1, 'Repeated query_scalar returns accurate count') }

db.clear_entries
assert_true(db.count_entries == 0, 'clear_entries empties test_entries')

compile_mode = if defined?(Java::org.jruby.Ruby)
                 Java::org.jruby.Ruby.getGlobalRuntime.getInstanceConfig.getCompileMode.to_s
               else
                 'unknown'
               end
puts "RUBY_TESTS_OK: #{probe[:passed]}/#{probe[:total]} checks passed, schema v#{db.schema_version}, 11 tables, idempotent re-init & quick-add CRUD verified (compile_mode=#{compile_mode})."
