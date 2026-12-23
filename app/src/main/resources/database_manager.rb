require 'bigdecimal'
require 'app_metrics'

class DatabaseManager
  DB_NAME = 'ruboto_android11_test.db'.freeze
  TABLE_NAME = 'test_entries'.freeze
  DB_SCHEMA_VERSION = 2

  SUPPORTED_UNITS = ['حبة', 'كرتون', 'شدة', 'دزن', 'كيس', 'نصف كيس', 'نص', 'دزة'].freeze

  REQUIRED_TABLES = %w[
    test_entries
    items
    customers
    suppliers
    invoices
    invoice_items
    transactions
    payments
    expenses
    settings
    database_version
  ].freeze

  DEFAULT_SETTINGS = {
    'store_name' => 'بقالة العزي للمواد الغذائية',
    'currency_symbol' => 'ر.ي',
    'printer_paper_width' => '80mm',
    'free_invoice_deduct_stock' => '1',
    'next_invoice_seq' => '1',
    'next_payment_seq' => '1'
  }.freeze

  @schema_mutex = Mutex.new
  @android_schema_ready = false
  @cached_android_integrity = nil

  class << self
    def android_schema_ready?
      @schema_mutex.synchronize { @android_schema_ready }
    end

    def cached_android_integrity
      @schema_mutex.synchronize { @cached_android_integrity }
    end

    def mark_android_schema_ready!(integrity)
      @schema_mutex.synchronize do
        @android_schema_ready = true
        @cached_android_integrity = integrity
      end
    end
  end

  attr_reader :last_integrity

  def initialize(context_or_adapter)
    @adapter = if context_or_adapter.respond_to?(:execute_sql)
                 context_or_adapter
               else
                 AndroidSqliteAdapter.new(context_or_adapter, DB_NAME)
               end
    if @adapter.is_a?(AndroidSqliteAdapter) && self.class.android_schema_ready?
      @last_integrity = self.class.cached_android_integrity
    else
      ensure_schema!
    end
  end

  def with_transaction(&block)
    if @adapter.respond_to?(:with_transaction)
      @adapter.with_transaction(&block)
    else
      yield
    end
  end

  def ensure_schema!
    started = AppMetrics.monotonic_ms
    @adapter.execute_sql('PRAGMA foreign_keys = ON')
    current_version = schema_version

    with_transaction do
      create_tables!
      create_indexes!
      seed_defaults!
      if current_version < DB_SCHEMA_VERSION
        @adapter.execute_sql("PRAGMA user_version = #{DB_SCHEMA_VERSION}")
      end
    end

    integrity = integrity_check
    @last_integrity = integrity
    if @adapter.is_a?(AndroidSqliteAdapter) && integrity[:ok]
      self.class.mark_android_schema_ready!(integrity)
    end
    elapsed = [AppMetrics.monotonic_ms - started, 0].max
    AppMetrics.record_db_init(elapsed, integrity[:ok])
    AppMetrics.record_success("تهيئة SQLite بنجاح (الإصدار #{integrity[:schema_version]})") if integrity[:ok]
  rescue StandardError => e
    AppMetrics.record_error('DatabaseManager.ensure_schema!', e)
    raise
  end

  def dashboard_summary
    {
      items: table_exists?('items') ? @adapter.query_scalar('SELECT COUNT(*) FROM items').to_i : 0,
      customers: table_exists?('customers') ? @adapter.query_scalar('SELECT COUNT(*) FROM customers').to_i : 0,
      invoices: table_exists?('invoices') ? @adapter.query_scalar('SELECT COUNT(*) FROM invoices').to_i : 0,
      expenses: table_exists?('expenses') ? @adapter.query_scalar('SELECT COUNT(*) FROM expenses').to_i : 0
    }
  rescue StandardError
    { items: 0, customers: 0, invoices: 0, expenses: 0 }
  end

  def add_quick_item(name:, unit:, sale_price:, stock_qty: '0')
    clean_name = name.to_s.strip
    raise ArgumentError, 'يرجى إدخال اسم الصنف' if clean_name.empty?

    clean_unit = unit.to_s.strip
    clean_unit = SUPPORTED_UNITS.first unless SUPPORTED_UNITS.include?(clean_unit)

    price_str = normalize_decimal_str(sale_price, 2, 'سعر البيع', allow_zero: true)
    qty_str = normalize_decimal_str(stock_qty, 3, 'الكمية', allow_zero: true)

    now = current_timestamp
    started = AppMetrics.monotonic_ms
    row_id = @adapter.insert_row('items', {
      'name' => clean_name,
      'unit' => clean_unit,
      'cost_price' => '0.00',
      'sale_price' => price_str,
      'stock_qty' => qty_str,
      'min_stock_qty' => '0',
      'is_active' => 1,
      'created_at' => now,
      'updated_at' => now
    })
    elapsed = [AppMetrics.monotonic_ms - started, 0].max
    AppMetrics.record_sqlite_write(elapsed)
    AppMetrics.record_success("تمت إضافة الصنف: #{clean_name}")
    { id: row_id, name: clean_name, unit: clean_unit, sale_price: price_str, stock_qty: qty_str }
  rescue StandardError => e
    raise ArgumentError, "الصنف «#{clean_name}» مسجل مسبقاً" if e.message.to_s =~ /UNIQUE/i
    raise
  end

  def add_quick_customer(name:, phone: '')
    clean_name = name.to_s.strip
    raise ArgumentError, 'يرجى إدخال اسم العميل' if clean_name.empty?

    clean_phone = normalize_digits(phone.to_s.strip)
    now = current_timestamp
    started = AppMetrics.monotonic_ms
    row_id = @adapter.insert_row('customers', {
      'name' => clean_name,
      'phone' => clean_phone.empty? ? nil : clean_phone,
      'credit_limit' => '0.00',
      'opening_balance' => '0.00',
      'current_balance' => '0.00',
      'is_active' => 1,
      'created_at' => now,
      'updated_at' => now
    })
    elapsed = [AppMetrics.monotonic_ms - started, 0].max
    AppMetrics.record_sqlite_write(elapsed)
    AppMetrics.record_success("تمت إضافة العميل: #{clean_name}")
    { id: row_id, name: clean_name, phone: clean_phone }
  rescue StandardError => e
    raise ArgumentError, "العميل «#{clean_name}» مسجل مسبقاً" if e.message.to_s =~ /UNIQUE/i
    raise
  end

  def add_quick_expense(category:, amount:, description: '')
    clean_cat = category.to_s.strip
    raise ArgumentError, 'يرجى إدخال نوع أو بيان المصروف' if clean_cat.empty?

    amount_str = normalize_decimal_str(amount, 2, 'المبلغ', allow_zero: false)
    clean_desc = description.to_s.strip
    now = current_timestamp
    today = now[0, 10]
    started = AppMetrics.monotonic_ms
    row_id = @adapter.insert_row('expenses', {
      'category' => clean_cat,
      'amount' => amount_str,
      'description' => clean_desc.empty? ? nil : clean_desc,
      'expense_date' => today,
      'created_at' => now
    })
    elapsed = [AppMetrics.monotonic_ms - started, 0].max
    AppMetrics.record_sqlite_write(elapsed)
    AppMetrics.record_success("تم تسجيل المصروف: #{clean_cat}")
    { id: row_id, category: clean_cat, amount: amount_str, expense_date: today }
  end

  def recent_items(limit = 15)
    @adapter.query_rows_hashes(
      "SELECT id, name, unit, sale_price, stock_qty FROM items ORDER BY id DESC LIMIT #{limit.to_i}"
    )
  rescue StandardError
    []
  end

  def recent_customers(limit = 15)
    @adapter.query_rows_hashes(
      "SELECT id, name, phone, current_balance FROM customers ORDER BY id DESC LIMIT #{limit.to_i}"
    )
  rescue StandardError
    []
  end

  def recent_expenses(limit = 15)
    @adapter.query_rows_hashes(
      "SELECT id, category, amount, expense_date FROM expenses ORDER BY id DESC LIMIT #{limit.to_i}"
    )
  rescue StandardError
    []
  end

  def schema_version
    @adapter.query_scalar('PRAGMA user_version').to_i
  end

  def table_exists?(table_name)
    count = @adapter.query_scalar(
      'SELECT COUNT(*) FROM sqlite_master WHERE type = ? AND name = ?',
      ['table', table_name.to_s]
    ).to_i
    count > 0
  end

  def table_count(table_name)
    raise ArgumentError, "اسم جدول غير صالح: #{table_name}" unless REQUIRED_TABLES.include?(table_name.to_s)

    @adapter.query_scalar("SELECT COUNT(*) FROM #{table_name}").to_i
  end

  def table_counts
    counts = {}
    REQUIRED_TABLES.each do |t|
      counts[t] = table_exists?(t) ? @adapter.query_scalar("SELECT COUNT(*) FROM #{t}").to_i : -1
    end
    counts
  end

  def integrity_check
    started = AppMetrics.monotonic_ms
    qc_row = @adapter.query_single_string('PRAGMA quick_check')
    missing = REQUIRED_TABLES.reject { |t| table_exists?(t) }
    ver = schema_version
    fk_on = @adapter.query_scalar('PRAGMA foreign_keys').to_i == 1
    ok = (qc_row.to_s.downcase == 'ok') && missing.empty? && ver >= DB_SCHEMA_VERSION
    elapsed = [AppMetrics.monotonic_ms - started, 0].max
    AppMetrics.record_sqlite_read(elapsed)
    {
      ok: ok,
      quick_check: qc_row.to_s,
      missing_tables: missing,
      schema_version: ver,
      foreign_keys_enabled: fk_on,
      elapsed_ms: elapsed
    }
  rescue StandardError => e
    AppMetrics.record_error('DatabaseManager.integrity_check', e)
    {
      ok: false,
      quick_check: e.message,
      missing_tables: [],
      schema_version: 0,
      foreign_keys_enabled: false,
      elapsed_ms: 0
    }
  end

  def get_setting(key, default = nil)
    rows = @adapter.query_rows_hashes(
      'SELECT setting_value FROM settings WHERE setting_key = ? LIMIT 1',
      [key.to_s]
    )
    rows.empty? ? default : rows.first['setting_value']
  end

  def set_setting(key, value)
    now = current_timestamp
    started = AppMetrics.monotonic_ms
    @adapter.execute_params(
      'INSERT INTO settings (setting_key, setting_value, updated_at) VALUES (?, ?, ?) ' \
      'ON CONFLICT(setting_key) DO UPDATE SET setting_value = excluded.setting_value, updated_at = excluded.updated_at',
      [key.to_s, value.to_s, now]
    )
    elapsed = [AppMetrics.monotonic_ms - started, 0].max
    AppMetrics.record_sqlite_write(elapsed)
    value.to_s
  end

  def all_settings
    started = AppMetrics.monotonic_ms
    rows = @adapter.query_rows_hashes(
      'SELECT setting_key, setting_value, updated_at FROM settings ORDER BY setting_key ASC'
    )
    elapsed = [AppMetrics.monotonic_ms - started, 0].max
    AppMetrics.record_sqlite_read(elapsed)
    result = DEFAULT_SETTINGS.dup
    rows.each { |r| result[r['setting_key']] = r['setting_value'] }
    result
  end

  def save_store_settings(store_name:, currency_symbol:, printer_paper_width:, free_invoice_deduct_stock:)
    clean_name = store_name.to_s.strip
    raise ArgumentError, 'يرجى إدخال اسم البقالة' if clean_name.empty?

    clean_currency = currency_symbol.to_s.strip
    raise ArgumentError, 'يرجى إدخال رمز العملة' if clean_currency.empty?

    clean_paper = printer_paper_width.to_s.strip
    unless %w[58mm 80mm].include?(clean_paper)
      raise ArgumentError, 'عرض الورق يجب أن يكون 58mm أو 80mm'
    end

    clean_deduct = %w[1 true نعم].include?(free_invoice_deduct_stock.to_s.strip) ? '1' : '0'

    started = AppMetrics.monotonic_ms
    with_transaction do
      set_setting('store_name', clean_name)
      set_setting('currency_symbol', clean_currency)
      set_setting('printer_paper_width', clean_paper)
      set_setting('free_invoice_deduct_stock', clean_deduct)
    end
    elapsed = [AppMetrics.monotonic_ms - started, 0].max
    AppMetrics.record_sqlite_write(elapsed)
    AppMetrics.record_success('تم حفظ إعدادات البقالة في SQLite')
    {
      store_name: clean_name,
      currency_symbol: clean_currency,
      printer_paper_width: clean_paper,
      free_invoice_deduct_stock: clean_deduct,
      elapsed_ms: elapsed
    }
  end

  def section_status(section_key)
    counts = table_counts
    case section_key.to_s
    when 'invoices'
      {
        title: 'الفواتير',
        subtitle: 'فواتير البيع والشراء والفاتورة الحرة والسند السريع',
        phase: 'المرحلة الرابعة (قيد الإعداد)',
        tables: [
          { name: 'invoices', label: 'رؤوس الفواتير', count: counts['invoices'] },
          { name: 'invoice_items', label: 'بنود الفواتير', count: counts['invoice_items'] }
        ]
      }
    when 'items'
      {
        title: 'الأصناف والمخزون',
        subtitle: 'إدارة المواد الغذائية والأسعار والوحدات وتنبيهات النقص',
        phase: 'المرحلة الثانية (الخطوة القادمة)',
        tables: [
          { name: 'items', label: 'الأصناف المسجلة', count: counts['items'] }
        ]
      }
    when 'customers'
      {
        title: 'العملاء',
        subtitle: 'سجل العملاء وحد الائتمان وكشف الحساب والتحصيل',
        phase: 'المرحلة الثالثة',
        tables: [
          { name: 'customers', label: 'العملاء المسجلون', count: counts['customers'] }
        ]
      }
    when 'suppliers'
      {
        title: 'الموردون',
        subtitle: 'سجل الموردين وفواتير المشتريات وسندات الصرف',
        phase: 'المرحلة الثالثة',
        tables: [
          { name: 'suppliers', label: 'الموردون المسجلون', count: counts['suppliers'] }
        ]
      }
    when 'accounts'
      {
        title: 'الحسابات',
        subtitle: 'القيود المالية اليومية والمصروفات وسندات القبض والصرف',
        phase: 'المرحلة الخامسة',
        tables: [
          { name: 'transactions', label: 'الحركات المالية', count: counts['transactions'] },
          { name: 'payments', label: 'السندات المالية', count: counts['payments'] },
          { name: 'expenses', label: 'المصروفات', count: counts['expenses'] }
        ]
      }
    when 'reports'
      {
        title: 'التقارير',
        subtitle: 'تقارير المبيعات والمشتريات والأرباح والديون وحركة المخزون',
        phase: 'المرحلة الخامسة والسادسة',
        tables: [
          { name: 'invoices', label: 'الفواتير المتاحة للتقارير', count: counts['invoices'] },
          { name: 'transactions', label: 'القيود المتاحة للتقارير', count: counts['transactions'] },
          { name: 'items', label: 'الأصناف المتاحة للجرد', count: counts['items'] }
        ]
      }
    when 'operations_log'
      {
        title: 'سجل العمليات',
        subtitle: 'التدقيق الزمني لحركات البيع والشراء والسندات والمصروفات',
        phase: 'المرحلة الخامسة',
        tables: [
          { name: 'transactions', label: 'حركات سجل العمليات', count: counts['transactions'] },
          { name: 'database_version', label: 'سجل ترقيات القاعدة', count: counts['database_version'] }
        ]
      }
    when 'backup'
      {
        title: 'النسخ الاحتياطي',
        subtitle: 'إنشاء نسخة محلية كاملة والتحقق من سلامتها واستعادتها بأمان',
        phase: 'المرحلة السابعة',
        tables: [
          { name: 'database_version', label: 'إصدار قاعدة البيانات', count: schema_version },
          { name: 'settings', label: 'إعدادات النظام', count: counts['settings'] },
          { name: 'test_entries', label: 'السجلات التجريبية المحفوظة', count: counts['test_entries'] }
        ]
      }
    else
      {
        title: 'القسم',
        subtitle: 'بنية قاعدة البيانات جاهزة في SQLite',
        phase: 'قيد التفعيل التدريجي',
        tables: [
          { name: 'settings', label: 'الإعدادات', count: counts['settings'] }
        ]
      }
    end
  end

  # Legacy compatibility methods for Phase 0 saved_records_activity.rb & tests
  def insert_entry(raw_name)
    name = raw_name.to_s.strip
    raise ArgumentError, 'الرجاء إدخال اسم صحيح غير فارغ' if name.empty?

    saved_at = current_timestamp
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

  private

  def current_timestamp
    Time.now.strftime('%Y-%m-%d %H:%M:%S')
  end

  def normalize_digits(text)
    text.to_s.tr('٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789')
  end

  def normalize_decimal_str(raw, scale, field_label, allow_zero: true)
    cleaned = normalize_digits(raw.to_s).strip
    cleaned = '0' if cleaned.empty? && allow_zero
    raise ArgumentError, "يرجى إدخال #{field_label} بشكل صحيح" if cleaned.empty?

    bd = BigDecimal(cleaned)
    raise ArgumentError, "#{field_label} لا يمكن أن يكون سالباً" if bd.negative?
    raise ArgumentError, "#{field_label} يجب أن يكون أكبر من صفر" if !allow_zero && bd.zero?

    rounded = bd.round(scale, BigDecimal::ROUND_HALF_UP).to_s('F')
    return rounded.sub(/\.0+\z/, '') if scale == 3 && rounded.include?('.')

    whole, frac = rounded.split('.', 2)
    "#{whole}.#{frac.to_s.ljust(scale, '0')[0, scale]}"
  rescue ArgumentError
    raise
  rescue StandardError
    raise ArgumentError, "يرجى إدخال #{field_label} رقمي صحيح"
  end

  def create_tables!
    @adapter.execute_sql(<<~SQL)
      CREATE TABLE IF NOT EXISTS #{TABLE_NAME} (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_name TEXT NOT NULL,
        saved_at TEXT NOT NULL
      )
    SQL

    @adapter.execute_sql(<<~SQL)
      CREATE TABLE IF NOT EXISTS items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE COLLATE NOCASE,
        unit TEXT NOT NULL CHECK (unit IN ('حبة','كرتون','شدة','دزن','كيس','نصف كيس','نص','دزة')),
        cost_price TEXT NOT NULL DEFAULT '0.00',
        sale_price TEXT NOT NULL DEFAULT '0.00',
        stock_qty TEXT NOT NULL DEFAULT '0',
        min_stock_qty TEXT NOT NULL DEFAULT '0',
        barcode TEXT,
        notes TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    SQL

    @adapter.execute_sql(<<~SQL)
      CREATE TABLE IF NOT EXISTS customers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE COLLATE NOCASE,
        phone TEXT,
        address TEXT,
        credit_limit TEXT NOT NULL DEFAULT '0.00',
        opening_balance TEXT NOT NULL DEFAULT '0.00',
        current_balance TEXT NOT NULL DEFAULT '0.00',
        notes TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    SQL

    @adapter.execute_sql(<<~SQL)
      CREATE TABLE IF NOT EXISTS suppliers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE COLLATE NOCASE,
        phone TEXT,
        address TEXT,
        opening_balance TEXT NOT NULL DEFAULT '0.00',
        current_balance TEXT NOT NULL DEFAULT '0.00',
        notes TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    SQL

    @adapter.execute_sql(<<~SQL)
      CREATE TABLE IF NOT EXISTS invoices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_number TEXT NOT NULL UNIQUE,
        invoice_type TEXT NOT NULL CHECK (invoice_type IN ('sale','purchase','free','quick_receipt')),
        payment_method TEXT NOT NULL CHECK (payment_method IN ('cash','credit','partial','free')),
        party_type TEXT CHECK (party_type IN ('customer','supplier','none')),
        customer_id INTEGER REFERENCES customers(id) ON DELETE RESTRICT,
        supplier_id INTEGER REFERENCES suppliers(id) ON DELETE RESTRICT,
        subtotal TEXT NOT NULL DEFAULT '0.00',
        discount TEXT NOT NULL DEFAULT '0.00',
        total_amount TEXT NOT NULL DEFAULT '0.00',
        paid_amount TEXT NOT NULL DEFAULT '0.00',
        remaining_amount TEXT NOT NULL DEFAULT '0.00',
        deduct_stock INTEGER NOT NULL DEFAULT 1,
        status TEXT NOT NULL DEFAULT 'posted' CHECK (status IN ('posted','cancelled','void')),
        notes TEXT,
        invoice_date TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    SQL

    @adapter.execute_sql(<<~SQL)
      CREATE TABLE IF NOT EXISTS invoice_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_id INTEGER NOT NULL REFERENCES invoices(id) ON DELETE CASCADE,
        item_id INTEGER REFERENCES items(id) ON DELETE RESTRICT,
        item_name TEXT NOT NULL,
        unit TEXT NOT NULL,
        quantity TEXT NOT NULL,
        unit_price TEXT NOT NULL,
        line_total TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    SQL

    @adapter.execute_sql(<<~SQL)
      CREATE TABLE IF NOT EXISTS transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tx_type TEXT NOT NULL CHECK (tx_type IN ('sale','purchase','customer_payment','supplier_payment','expense','opening','adjustment','free_issue')),
        party_type TEXT NOT NULL CHECK (party_type IN ('customer','supplier','store')),
        party_id INTEGER,
        invoice_id INTEGER REFERENCES invoices(id) ON DELETE SET NULL,
        payment_id INTEGER,
        direction TEXT NOT NULL CHECK (direction IN ('debit','credit','neutral')),
        amount TEXT NOT NULL,
        balance_after TEXT NOT NULL DEFAULT '0.00',
        description TEXT NOT NULL,
        tx_date TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    SQL

    @adapter.execute_sql(<<~SQL)
      CREATE TABLE IF NOT EXISTS payments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        payment_number TEXT NOT NULL UNIQUE,
        payment_type TEXT NOT NULL CHECK (payment_type IN ('receipt','disbursement')),
        party_type TEXT NOT NULL CHECK (party_type IN ('customer','supplier')),
        customer_id INTEGER REFERENCES customers(id) ON DELETE RESTRICT,
        supplier_id INTEGER REFERENCES suppliers(id) ON DELETE RESTRICT,
        invoice_id INTEGER REFERENCES invoices(id) ON DELETE SET NULL,
        amount TEXT NOT NULL,
        payment_method TEXT NOT NULL DEFAULT 'cash',
        notes TEXT,
        payment_date TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    SQL

    @adapter.execute_sql(<<~SQL)
      CREATE TABLE IF NOT EXISTS expenses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        category TEXT NOT NULL,
        amount TEXT NOT NULL,
        description TEXT,
        expense_date TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    SQL

    @adapter.execute_sql(<<~SQL)
      CREATE TABLE IF NOT EXISTS settings (
        setting_key TEXT PRIMARY KEY,
        setting_value TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    SQL

    @adapter.execute_sql(<<~SQL)
      CREATE TABLE IF NOT EXISTS database_version (
        version INTEGER PRIMARY KEY,
        description TEXT NOT NULL,
        applied_at TEXT NOT NULL
      )
    SQL
  end

  def create_indexes!
    [
      'CREATE INDEX IF NOT EXISTS idx_items_name ON items(name)',
      'CREATE INDEX IF NOT EXISTS idx_customers_name ON customers(name)',
      'CREATE INDEX IF NOT EXISTS idx_suppliers_name ON suppliers(name)',
      'CREATE INDEX IF NOT EXISTS idx_invoices_number_date ON invoices(invoice_number, invoice_date)',
      'CREATE INDEX IF NOT EXISTS idx_invoice_items_invoice ON invoice_items(invoice_id)',
      'CREATE INDEX IF NOT EXISTS idx_transactions_party_date ON transactions(party_type, party_id, tx_date)',
      'CREATE INDEX IF NOT EXISTS idx_payments_party_date ON payments(party_type, payment_date)',
      'CREATE INDEX IF NOT EXISTS idx_expenses_date ON expenses(expense_date)'
    ].each { |sql| @adapter.execute_sql(sql) }
  end

  def seed_defaults!
    now = current_timestamp
    DEFAULT_SETTINGS.each do |k, v|
      @adapter.execute_params(
        'INSERT OR IGNORE INTO settings (setting_key, setting_value, updated_at) VALUES (?, ?, ?)',
        [k, v, now]
      )
    end

    @adapter.execute_params(
      'INSERT OR IGNORE INTO database_version (version, description, applied_at) VALUES (?, ?, ?)',
      [1, 'المرحلة التجريبية: جدول السجلات الأساسية test_entries', now]
    )
    @adapter.execute_params(
      'INSERT OR IGNORE INTO database_version (version, description, applied_at) VALUES (?, ?, ?)',
      [2, 'المرحلة الأولى: البنية الكاملة لنظام بقالة العزي (10 جداول + فهارس + قيود)', now]
    )
  end

  class AndroidSqliteAdapter
    def initialize(context, db_name)
      @context = context
      @db_name = db_name
    end

    def open_db
      if @db.nil? || !@db.isOpen
        @db = @context.openOrCreateDatabase(@db_name, Java::android.content.Context::MODE_PRIVATE, nil)
        @db.execSQL('PRAGMA foreign_keys = ON')
      end
      @db
    end

    def with_transaction
      db = open_db
      db.beginTransaction
      begin
        result = yield
        db.setTransactionSuccessful
        result
      ensure
        db.endTransaction if db.inTransaction
      end
    end

    def execute_sql(sql)
      open_db.execSQL(sql)
    end

    def execute_params(sql, args = [])
      str_args = args.map { |a| a.nil? ? nil : a.to_s }.to_java(:string)
      open_db.execSQL(sql, str_args)
    end

    def insert_row(table, values)
      cv = Java::android.content.ContentValues.new
      values.each do |k, v|
        if v.nil?
          cv.putNull(k.to_s)
        else
          cv.put(k.to_s, v.to_s)
        end
      end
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

    def query_rows_hashes(sql, args = [])
      bind_args = args.empty? ? nil : args.map { |a| a.nil? ? nil : a.to_s }.to_java(:string)
      cursor = open_db.rawQuery(sql, bind_args)
      rows = []
      begin
        col_count = cursor.getColumnCount
        col_names = (0...col_count).map { |i| cursor.getColumnName(i) }
        while cursor.moveToNext
          row = {}
          col_names.each_with_index do |col, idx|
            row[col] = read_cursor_value(cursor, idx)
          end
          rows << row
        end
      ensure
        cursor.close if cursor
      end
      rows
    end

    def query_scalar(sql, args = [])
      bind_args = args.empty? ? nil : args.map { |a| a.nil? ? nil : a.to_s }.to_java(:string)
      cursor = open_db.rawQuery(sql, bind_args)
      begin
        cursor.moveToFirst ? cursor.getLong(0) : 0
      ensure
        cursor.close if cursor
      end
    end

    def query_single_string(sql, args = [])
      bind_args = args.empty? ? nil : args.map { |a| a.nil? ? nil : a.to_s }.to_java(:string)
      cursor = open_db.rawQuery(sql, bind_args)
      begin
        cursor.moveToFirst ? cursor.getString(0) : nil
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

    private

    def read_cursor_value(cursor, idx)
      case cursor.getType(idx)
      when Java::android.database.Cursor::FIELD_TYPE_NULL
        nil
      when Java::android.database.Cursor::FIELD_TYPE_INTEGER
        cursor.getLong(idx)
      when Java::android.database.Cursor::FIELD_TYPE_FLOAT
        cursor.getDouble(idx)
      else
        cursor.getString(idx)
      end
    end
  end
end
