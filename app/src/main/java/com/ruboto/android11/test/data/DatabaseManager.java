package com.ruboto.android11.test.data;

import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteConstraintException;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;

import com.ruboto.android11.test.core.AppMetrics;
import com.ruboto.android11.test.core.UiUtils;
import com.ruboto.android11.test.data.Models.CustomerRecord;
import com.ruboto.android11.test.data.Models.DashboardSummary;
import com.ruboto.android11.test.data.Models.ExpenseRecord;
import com.ruboto.android11.test.data.Models.IntegrityReport;
import com.ruboto.android11.test.data.Models.ItemRecord;
import com.ruboto.android11.test.data.Models.SavedEntry;
import com.ruboto.android11.test.data.Models.SectionInfo;
import com.ruboto.android11.test.data.Models.SettingsData;
import com.ruboto.android11.test.data.Models.SupplierRecord;
import com.ruboto.android11.test.data.Models.TableStat;

import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.Date;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Native Java SQLiteOpenHelper preserving 100% schema & filename compatibility
 * with the existing Ruboto/Ruby database (ruboto_android11_test.db, version 2,
 * all 11 tables, all columns, all constraints, all indexes, zero destructive migrations).
 */
public final class DatabaseManager extends SQLiteOpenHelper {

    public static final String DB_NAME = "ruboto_android11_test.db";
    public static final String TABLE_TEST_ENTRIES = "test_entries";
    public static final int DB_SCHEMA_VERSION = 2;

    public static final List<String> SUPPORTED_UNITS = Collections.unmodifiableList(Arrays.asList(
            "حبة", "كرتون", "شدة", "دزن", "كيس", "نصف كيس", "نص", "دزة"
    ));

    public static final List<String> REQUIRED_TABLES = Collections.unmodifiableList(Arrays.asList(
            "test_entries",
            "items",
            "customers",
            "suppliers",
            "invoices",
            "invoice_items",
            "transactions",
            "payments",
            "expenses",
            "settings",
            "database_version"
    ));

    public static final Map<String, String> DEFAULT_SETTINGS;

    static {
        Map<String, String> map = new LinkedHashMap<>();
        map.put("store_name", "بقالة العزي للمواد الغذائية");
        map.put("currency_symbol", "ر.ي");
        map.put("printer_paper_width", "80mm");
        map.put("free_invoice_deduct_stock", "1");
        map.put("next_invoice_seq", "1");
        map.put("next_payment_seq", "1");
        DEFAULT_SETTINGS = Collections.unmodifiableMap(map);
    }

    private static volatile DatabaseManager instance;

    private volatile IntegrityReport lastIntegrity;

    private DatabaseManager(Context context) {
        super(context.getApplicationContext(), DB_NAME, null, DB_SCHEMA_VERSION);
    }

    public static DatabaseManager getInstance(Context context) {
        if (instance == null) {
            synchronized (DatabaseManager.class) {
                if (instance == null) {
                    instance = new DatabaseManager(context.getApplicationContext());
                }
            }
        }
        return instance;
    }

    public IntegrityReport getLastIntegrity() {
        return lastIntegrity;
    }

    @Override
    public void onConfigure(SQLiteDatabase db) {
        super.onConfigure(db);
        db.setForeignKeyConstraintsEnabled(true);
    }

    @Override
    public void onCreate(SQLiteDatabase db) {
        ensureSchemaNonDestructive(db);
    }

    @Override
    public void onUpgrade(SQLiteDatabase db, int oldVersion, int newVersion) {
        // Non-destructive upgrade: preserves every existing row and table.
        ensureSchemaNonDestructive(db);
    }

    @Override
    public void onDowngrade(SQLiteDatabase db, int oldVersion, int newVersion) {
        // Never wipe user data on version mismatch.
        ensureSchemaNonDestructive(db);
    }

    public void initializeAndVerify() {
        long start = AppMetrics.monotonicMs();
        SQLiteDatabase db = getWritableDatabase();
        ensureSchemaNonDestructive(db);
        IntegrityReport report = integrityCheck();
        lastIntegrity = report;
        double elapsed = Math.max(0.0, AppMetrics.monotonicMs() - start);
        AppMetrics.recordDbInit(elapsed, report.ok);
        if (report.ok) {
            AppMetrics.recordSuccess("تهيئة SQLite بنجاح (الإصدار " + report.schemaVersion + ")");
        }
    }

    private void ensureSchemaNonDestructive(SQLiteDatabase db) {
        db.beginTransaction();
        try {
            createTables(db);
            createIndexes(db);
            seedDefaults(db);
            db.setTransactionSuccessful();
        } finally {
            db.endTransaction();
        }
    }

    private void createTables(SQLiteDatabase db) {
        db.execSQL("CREATE TABLE IF NOT EXISTS test_entries ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                + "user_name TEXT NOT NULL, "
                + "saved_at TEXT NOT NULL)");

        db.execSQL("CREATE TABLE IF NOT EXISTS items ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                + "name TEXT NOT NULL UNIQUE COLLATE NOCASE, "
                + "unit TEXT NOT NULL CHECK (unit IN ('حبة','كرتون','شدة','دزن','كيس','نصف كيس','نص','دزة')), "
                + "cost_price TEXT NOT NULL DEFAULT '0.00', "
                + "sale_price TEXT NOT NULL DEFAULT '0.00', "
                + "stock_qty TEXT NOT NULL DEFAULT '0', "
                + "min_stock_qty TEXT NOT NULL DEFAULT '0', "
                + "barcode TEXT, "
                + "notes TEXT, "
                + "is_active INTEGER NOT NULL DEFAULT 1, "
                + "created_at TEXT NOT NULL, "
                + "updated_at TEXT NOT NULL)");

        db.execSQL("CREATE TABLE IF NOT EXISTS customers ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                + "name TEXT NOT NULL UNIQUE COLLATE NOCASE, "
                + "phone TEXT, "
                + "address TEXT, "
                + "credit_limit TEXT NOT NULL DEFAULT '0.00', "
                + "opening_balance TEXT NOT NULL DEFAULT '0.00', "
                + "current_balance TEXT NOT NULL DEFAULT '0.00', "
                + "notes TEXT, "
                + "is_active INTEGER NOT NULL DEFAULT 1, "
                + "created_at TEXT NOT NULL, "
                + "updated_at TEXT NOT NULL)");

        db.execSQL("CREATE TABLE IF NOT EXISTS suppliers ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                + "name TEXT NOT NULL UNIQUE COLLATE NOCASE, "
                + "phone TEXT, "
                + "address TEXT, "
                + "opening_balance TEXT NOT NULL DEFAULT '0.00', "
                + "current_balance TEXT NOT NULL DEFAULT '0.00', "
                + "notes TEXT, "
                + "is_active INTEGER NOT NULL DEFAULT 1, "
                + "created_at TEXT NOT NULL, "
                + "updated_at TEXT NOT NULL)");

        db.execSQL("CREATE TABLE IF NOT EXISTS invoices ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                + "invoice_number TEXT NOT NULL UNIQUE, "
                + "invoice_type TEXT NOT NULL CHECK (invoice_type IN ('sale','purchase','free','quick_receipt')), "
                + "payment_method TEXT NOT NULL CHECK (payment_method IN ('cash','credit','partial','free')), "
                + "party_type TEXT CHECK (party_type IN ('customer','supplier','none')), "
                + "customer_id INTEGER REFERENCES customers(id) ON DELETE RESTRICT, "
                + "supplier_id INTEGER REFERENCES suppliers(id) ON DELETE RESTRICT, "
                + "subtotal TEXT NOT NULL DEFAULT '0.00', "
                + "discount TEXT NOT NULL DEFAULT '0.00', "
                + "total_amount TEXT NOT NULL DEFAULT '0.00', "
                + "paid_amount TEXT NOT NULL DEFAULT '0.00', "
                + "remaining_amount TEXT NOT NULL DEFAULT '0.00', "
                + "deduct_stock INTEGER NOT NULL DEFAULT 1, "
                + "status TEXT NOT NULL DEFAULT 'posted' CHECK (status IN ('posted','cancelled','void')), "
                + "notes TEXT, "
                + "invoice_date TEXT NOT NULL, "
                + "created_at TEXT NOT NULL, "
                + "updated_at TEXT NOT NULL)");

        db.execSQL("CREATE TABLE IF NOT EXISTS invoice_items ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                + "invoice_id INTEGER NOT NULL REFERENCES invoices(id) ON DELETE CASCADE, "
                + "item_id INTEGER REFERENCES items(id) ON DELETE RESTRICT, "
                + "item_name TEXT NOT NULL, "
                + "unit TEXT NOT NULL, "
                + "quantity TEXT NOT NULL, "
                + "unit_price TEXT NOT NULL, "
                + "line_total TEXT NOT NULL, "
                + "created_at TEXT NOT NULL)");

        db.execSQL("CREATE TABLE IF NOT EXISTS transactions ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                + "tx_type TEXT NOT NULL CHECK (tx_type IN ('sale','purchase','customer_payment','supplier_payment','expense','opening','adjustment','free_issue')), "
                + "party_type TEXT NOT NULL CHECK (party_type IN ('customer','supplier','store')), "
                + "party_id INTEGER, "
                + "invoice_id INTEGER REFERENCES invoices(id) ON DELETE SET NULL, "
                + "payment_id INTEGER, "
                + "direction TEXT NOT NULL CHECK (direction IN ('debit','credit','neutral')), "
                + "amount TEXT NOT NULL, "
                + "balance_after TEXT NOT NULL DEFAULT '0.00', "
                + "description TEXT NOT NULL, "
                + "tx_date TEXT NOT NULL, "
                + "created_at TEXT NOT NULL)");

        db.execSQL("CREATE TABLE IF NOT EXISTS payments ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                + "payment_number TEXT NOT NULL UNIQUE, "
                + "payment_type TEXT NOT NULL CHECK (payment_type IN ('receipt','disbursement')), "
                + "party_type TEXT NOT NULL CHECK (party_type IN ('customer','supplier')), "
                + "customer_id INTEGER REFERENCES customers(id) ON DELETE RESTRICT, "
                + "supplier_id INTEGER REFERENCES suppliers(id) ON DELETE RESTRICT, "
                + "invoice_id INTEGER REFERENCES invoices(id) ON DELETE SET NULL, "
                + "amount TEXT NOT NULL, "
                + "payment_method TEXT NOT NULL DEFAULT 'cash', "
                + "notes TEXT, "
                + "payment_date TEXT NOT NULL, "
                + "created_at TEXT NOT NULL)");

        db.execSQL("CREATE TABLE IF NOT EXISTS expenses ("
                + "id INTEGER PRIMARY KEY AUTOINCREMENT, "
                + "category TEXT NOT NULL, "
                + "amount TEXT NOT NULL, "
                + "description TEXT, "
                + "expense_date TEXT NOT NULL, "
                + "created_at TEXT NOT NULL)");

        db.execSQL("CREATE TABLE IF NOT EXISTS settings ("
                + "setting_key TEXT PRIMARY KEY, "
                + "setting_value TEXT NOT NULL, "
                + "updated_at TEXT NOT NULL)");

        db.execSQL("CREATE TABLE IF NOT EXISTS database_version ("
                + "version INTEGER PRIMARY KEY, "
                + "description TEXT NOT NULL, "
                + "applied_at TEXT NOT NULL)");
    }

    private void createIndexes(SQLiteDatabase db) {
        String[] indexes = {
                "CREATE INDEX IF NOT EXISTS idx_items_name ON items(name)",
                "CREATE INDEX IF NOT EXISTS idx_customers_name ON customers(name)",
                "CREATE INDEX IF NOT EXISTS idx_suppliers_name ON suppliers(name)",
                "CREATE INDEX IF NOT EXISTS idx_invoices_number_date ON invoices(invoice_number, invoice_date)",
                "CREATE INDEX IF NOT EXISTS idx_invoice_items_invoice ON invoice_items(invoice_id)",
                "CREATE INDEX IF NOT EXISTS idx_transactions_party_date ON transactions(party_type, party_id, tx_date)",
                "CREATE INDEX IF NOT EXISTS idx_payments_party_date ON payments(party_type, payment_date)",
                "CREATE INDEX IF NOT EXISTS idx_expenses_date ON expenses(expense_date)"
        };
        for (String sql : indexes) {
            db.execSQL(sql);
        }
    }

    private void seedDefaults(SQLiteDatabase db) {
        String now = currentTimestamp();
        for (Map.Entry<String, String> entry : DEFAULT_SETTINGS.entrySet()) {
            db.execSQL(
                    "INSERT OR IGNORE INTO settings (setting_key, setting_value, updated_at) VALUES (?, ?, ?)",
                    new Object[]{entry.getKey(), entry.getValue(), now}
            );
        }
        db.execSQL(
                "INSERT OR IGNORE INTO database_version (version, description, applied_at) VALUES (?, ?, ?)",
                new Object[]{1, "المرحلة التجريبية: جدول السجلات الأساسية test_entries", now}
        );
        db.execSQL(
                "INSERT OR IGNORE INTO database_version (version, description, applied_at) VALUES (?, ?, ?)",
                new Object[]{2, "المرحلة الأولى: البنية الكاملة لنظام بقالة العزي (10 جداول + فهارس + قيود)", now}
        );
    }

    private String currentTimestamp() {
        return new SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(new Date());
    }

    public int schemaVersion() {
        return (int) queryScalar(getReadableDatabase(), "PRAGMA user_version", null);
    }

    public boolean tableExists(String tableName) {
        return queryScalar(
                getReadableDatabase(),
                "SELECT COUNT(*) FROM sqlite_master WHERE type = ? AND name = ?",
                new String[]{"table", tableName}
        ) > 0;
    }

    public int tableCount(String tableName) {
        if (!REQUIRED_TABLES.contains(tableName)) {
            throw new IllegalArgumentException("اسم جدول غير صالح: " + tableName);
        }
        return (int) queryScalar(getReadableDatabase(), "SELECT COUNT(*) FROM " + tableName, null);
    }

    public Map<String, Integer> tableCounts() {
        Map<String, Integer> map = new LinkedHashMap<>();
        for (String table : REQUIRED_TABLES) {
            map.put(table, tableExists(table) ? (int) queryScalar(getReadableDatabase(), "SELECT COUNT(*) FROM " + table, null) : -1);
        }
        return map;
    }

    public DashboardSummary dashboardSummary() {
        try {
            SQLiteDatabase db = getReadableDatabase();
            return new DashboardSummary(
                    (int) queryScalar(db, "SELECT COUNT(*) FROM items", null),
                    (int) queryScalar(db, "SELECT COUNT(*) FROM customers", null),
                    (int) queryScalar(db, "SELECT COUNT(*) FROM suppliers", null),
                    (int) queryScalar(db, "SELECT COUNT(*) FROM invoices", null),
                    (int) queryScalar(db, "SELECT COUNT(*) FROM expenses", null)
            );
        } catch (Exception e) {
            AppMetrics.recordError("DatabaseManager.dashboardSummary", e);
            return new DashboardSummary(0, 0, 0, 0, 0);
        }
    }

    public IntegrityReport integrityCheck() {
        long start = AppMetrics.monotonicMs();
        try {
            SQLiteDatabase db = getReadableDatabase();
            String qc = querySingleString(db, "PRAGMA quick_check", null);
            List<String> missing = new ArrayList<>();
            for (String table : REQUIRED_TABLES) {
                if (!tableExists(table)) {
                    missing.add(table);
                }
            }
            int version = (int) queryScalar(db, "PRAGMA user_version", null);
            boolean fkOn = queryScalar(db, "PRAGMA foreign_keys", null) == 1L;
            boolean ok = "ok".equalsIgnoreCase(qc) && missing.isEmpty() && version >= DB_SCHEMA_VERSION;
            double elapsed = Math.max(0.0, AppMetrics.monotonicMs() - start);
            AppMetrics.recordSqliteRead(elapsed);
            IntegrityReport report = new IntegrityReport(ok, qc == null ? "" : qc, missing, version, fkOn, elapsed);
            lastIntegrity = report;
            return report;
        } catch (Exception e) {
            AppMetrics.recordError("DatabaseManager.integrityCheck", e);
            return new IntegrityReport(false, String.valueOf(e.getMessage()), Collections.emptyList(), 0, false, 0.0);
        }
    }

    // region Items CRUD
    public ItemRecord addQuickItem(String name, String unit, String salePrice, String stockQty) {
        String cleanName = requireNonEmpty(name, "يرجى إدخال اسم الصنف");
        String cleanUnit = SUPPORTED_UNITS.contains(unit) ? unit : SUPPORTED_UNITS.get(0);
        String priceStr = UiUtils.normalizeDecimalStr(salePrice, 2, "سعر البيع", true);
        String qtyStr = UiUtils.normalizeDecimalStr(stockQty, 3, "الكمية", true);
        String now = currentTimestamp();
        long start = AppMetrics.monotonicMs();
        ContentValues cv = new ContentValues();
        cv.put("name", cleanName);
        cv.put("unit", cleanUnit);
        cv.put("cost_price", "0.00");
        cv.put("sale_price", priceStr);
        cv.put("stock_qty", qtyStr);
        cv.put("min_stock_qty", "0");
        cv.put("is_active", 1);
        cv.put("created_at", now);
        cv.put("updated_at", now);
        try {
            long id = getWritableDatabase().insertOrThrow("items", null, cv);
            AppMetrics.recordSqliteWrite(Math.max(0.0, AppMetrics.monotonicMs() - start));
            AppMetrics.recordSuccess("تمت إضافة الصنف: " + cleanName);
            return new ItemRecord(id, cleanName, cleanUnit, "0.00", priceStr, qtyStr, "0", "");
        } catch (SQLiteConstraintException e) {
            throw new IllegalArgumentException("الصنف «" + cleanName + "» مسجل مسبقاً");
        }
    }

    public ItemRecord updateItem(long id, String name, String unit, String salePrice, String stockQty) {
        String cleanName = requireNonEmpty(name, "يرجى إدخال اسم الصنف");
        String cleanUnit = SUPPORTED_UNITS.contains(unit) ? unit : SUPPORTED_UNITS.get(0);
        String priceStr = UiUtils.normalizeDecimalStr(salePrice, 2, "سعر البيع", true);
        String qtyStr = UiUtils.normalizeDecimalStr(stockQty, 3, "الكمية", true);
        String now = currentTimestamp();
        long start = AppMetrics.monotonicMs();
        ContentValues cv = new ContentValues();
        cv.put("name", cleanName);
        cv.put("unit", cleanUnit);
        cv.put("sale_price", priceStr);
        cv.put("stock_qty", qtyStr);
        cv.put("updated_at", now);
        try {
            getWritableDatabase().update("items", cv, "id = ?", new String[]{String.valueOf(id)});
            AppMetrics.recordSqliteWrite(Math.max(0.0, AppMetrics.monotonicMs() - start));
            AppMetrics.recordSuccess("تم تعديل الصنف: " + cleanName);
            return new ItemRecord(id, cleanName, cleanUnit, "0.00", priceStr, qtyStr, "0", "");
        } catch (SQLiteConstraintException e) {
            throw new IllegalArgumentException("الصنف «" + cleanName + "» مسجل مسبقاً");
        }
    }

    public void deleteItem(long id) {
        getWritableDatabase().delete("items", "id = ?", new String[]{String.valueOf(id)});
        AppMetrics.recordSuccess("تم حذف الصنف");
    }

    public List<ItemRecord> recentItems(int limit) {
        List<ItemRecord> list = new ArrayList<>();
        try (Cursor c = getReadableDatabase().rawQuery(
                "SELECT id, name, unit, cost_price, sale_price, stock_qty, min_stock_qty, notes FROM items ORDER BY id DESC LIMIT ?",
                new String[]{String.valueOf(limit)}
        )) {
            while (c.moveToNext()) {
                list.add(new ItemRecord(
                        c.getLong(0),
                        safeString(c, 1),
                        safeString(c, 2),
                        safeString(c, 3),
                        safeString(c, 4),
                        safeString(c, 5),
                        safeString(c, 6),
                        safeString(c, 7)
                ));
            }
        }
        return list;
    }
    // endregion

    // region Customers CRUD
    public CustomerRecord addQuickCustomer(String name, String phone) {
        String cleanName = requireNonEmpty(name, "يرجى إدخال اسم العميل");
        String cleanPhone = UiUtils.englishDigits(phone == null ? "" : phone).trim();
        String now = currentTimestamp();
        long start = AppMetrics.monotonicMs();
        ContentValues cv = new ContentValues();
        cv.put("name", cleanName);
        if (cleanPhone.isEmpty()) {
            cv.putNull("phone");
        } else {
            cv.put("phone", cleanPhone);
        }
        cv.put("credit_limit", "0.00");
        cv.put("opening_balance", "0.00");
        cv.put("current_balance", "0.00");
        cv.put("is_active", 1);
        cv.put("created_at", now);
        cv.put("updated_at", now);
        try {
            long id = getWritableDatabase().insertOrThrow("customers", null, cv);
            AppMetrics.recordSqliteWrite(Math.max(0.0, AppMetrics.monotonicMs() - start));
            AppMetrics.recordSuccess("تمت إضافة العميل: " + cleanName);
            return new CustomerRecord(id, cleanName, cleanPhone, "", "0.00", "");
        } catch (SQLiteConstraintException e) {
            throw new IllegalArgumentException("العميل «" + cleanName + "» مسجل مسبقاً");
        }
    }

    public CustomerRecord updateCustomer(long id, String name, String phone) {
        String cleanName = requireNonEmpty(name, "يرجى إدخال اسم العميل");
        String cleanPhone = UiUtils.englishDigits(phone == null ? "" : phone).trim();
        String now = currentTimestamp();
        ContentValues cv = new ContentValues();
        cv.put("name", cleanName);
        if (cleanPhone.isEmpty()) {
            cv.putNull("phone");
        } else {
            cv.put("phone", cleanPhone);
        }
        cv.put("updated_at", now);
        try {
            getWritableDatabase().update("customers", cv, "id = ?", new String[]{String.valueOf(id)});
            AppMetrics.recordSuccess("تم تعديل العميل: " + cleanName);
            return new CustomerRecord(id, cleanName, cleanPhone, "", "0.00", "");
        } catch (SQLiteConstraintException e) {
            throw new IllegalArgumentException("العميل «" + cleanName + "» مسجل مسبقاً");
        }
    }

    public void deleteCustomer(long id) {
        getWritableDatabase().delete("customers", "id = ?", new String[]{String.valueOf(id)});
        AppMetrics.recordSuccess("تم حذف العميل");
    }

    public List<CustomerRecord> recentCustomers(int limit) {
        List<CustomerRecord> list = new ArrayList<>();
        try (Cursor c = getReadableDatabase().rawQuery(
                "SELECT id, name, phone, address, current_balance, notes FROM customers ORDER BY id DESC LIMIT ?",
                new String[]{String.valueOf(limit)}
        )) {
            while (c.moveToNext()) {
                list.add(new CustomerRecord(
                        c.getLong(0),
                        safeString(c, 1),
                        safeString(c, 2),
                        safeString(c, 3),
                        safeString(c, 4),
                        safeString(c, 5)
                ));
            }
        }
        return list;
    }
    // endregion

    // region Suppliers CRUD
    public SupplierRecord addQuickSupplier(String name, String phone) {
        String cleanName = requireNonEmpty(name, "يرجى إدخال اسم المورد");
        String cleanPhone = UiUtils.englishDigits(phone == null ? "" : phone).trim();
        String now = currentTimestamp();
        ContentValues cv = new ContentValues();
        cv.put("name", cleanName);
        if (cleanPhone.isEmpty()) {
            cv.putNull("phone");
        } else {
            cv.put("phone", cleanPhone);
        }
        cv.put("opening_balance", "0.00");
        cv.put("current_balance", "0.00");
        cv.put("is_active", 1);
        cv.put("created_at", now);
        cv.put("updated_at", now);
        try {
            long id = getWritableDatabase().insertOrThrow("suppliers", null, cv);
            AppMetrics.recordSuccess("تمت إضافة المورد: " + cleanName);
            return new SupplierRecord(id, cleanName, cleanPhone, "", "0.00", "");
        } catch (SQLiteConstraintException e) {
            throw new IllegalArgumentException("المورد «" + cleanName + "» مسجل مسبقاً");
        }
    }

    public SupplierRecord updateSupplier(long id, String name, String phone) {
        String cleanName = requireNonEmpty(name, "يرجى إدخال اسم المورد");
        String cleanPhone = UiUtils.englishDigits(phone == null ? "" : phone).trim();
        String now = currentTimestamp();
        ContentValues cv = new ContentValues();
        cv.put("name", cleanName);
        if (cleanPhone.isEmpty()) {
            cv.putNull("phone");
        } else {
            cv.put("phone", cleanPhone);
        }
        cv.put("updated_at", now);
        try {
            getWritableDatabase().update("suppliers", cv, "id = ?", new String[]{String.valueOf(id)});
            AppMetrics.recordSuccess("تم تعديل المورد: " + cleanName);
            return new SupplierRecord(id, cleanName, cleanPhone, "", "0.00", "");
        } catch (SQLiteConstraintException e) {
            throw new IllegalArgumentException("المورد «" + cleanName + "» مسجل مسبقاً");
        }
    }

    public void deleteSupplier(long id) {
        getWritableDatabase().delete("suppliers", "id = ?", new String[]{String.valueOf(id)});
        AppMetrics.recordSuccess("تم حذف المورد");
    }

    public List<SupplierRecord> recentSuppliers(int limit) {
        List<SupplierRecord> list = new ArrayList<>();
        try (Cursor c = getReadableDatabase().rawQuery(
                "SELECT id, name, phone, address, current_balance, notes FROM suppliers ORDER BY id DESC LIMIT ?",
                new String[]{String.valueOf(limit)}
        )) {
            while (c.moveToNext()) {
                list.add(new SupplierRecord(
                        c.getLong(0),
                        safeString(c, 1),
                        safeString(c, 2),
                        safeString(c, 3),
                        safeString(c, 4),
                        safeString(c, 5)
                ));
            }
        }
        return list;
    }
    // endregion

    // region Expenses CRUD
    public ExpenseRecord addQuickExpense(String category, String amount, String description) {
        String cleanCat = requireNonEmpty(category, "يرجى إدخال نوع أو بيان المصروف");
        String amountStr = UiUtils.normalizeDecimalStr(amount, 2, "المبلغ", false);
        String cleanDesc = description == null ? "" : description.trim();
        String now = currentTimestamp();
        String today = now.substring(0, 10);
        ContentValues cv = new ContentValues();
        cv.put("category", cleanCat);
        cv.put("amount", amountStr);
        if (cleanDesc.isEmpty()) {
            cv.putNull("description");
        } else {
            cv.put("description", cleanDesc);
        }
        cv.put("expense_date", today);
        cv.put("created_at", now);
        long id = getWritableDatabase().insertOrThrow("expenses", null, cv);
        AppMetrics.recordSuccess("تم تسجيل المصروف: " + cleanCat);
        return new ExpenseRecord(id, cleanCat, amountStr, cleanDesc, today);
    }

    public ExpenseRecord updateExpense(long id, String category, String amount, String description) {
        String cleanCat = requireNonEmpty(category, "يرجى إدخال نوع أو بيان المصروف");
        String amountStr = UiUtils.normalizeDecimalStr(amount, 2, "المبلغ", false);
        String cleanDesc = description == null ? "" : description.trim();
        ContentValues cv = new ContentValues();
        cv.put("category", cleanCat);
        cv.put("amount", amountStr);
        if (cleanDesc.isEmpty()) {
            cv.putNull("description");
        } else {
            cv.put("description", cleanDesc);
        }
        getWritableDatabase().update("expenses", cv, "id = ?", new String[]{String.valueOf(id)});
        AppMetrics.recordSuccess("تم تعديل المصروف: " + cleanCat);
        return new ExpenseRecord(id, cleanCat, amountStr, cleanDesc, currentTimestamp().substring(0, 10));
    }

    public void deleteExpense(long id) {
        getWritableDatabase().delete("expenses", "id = ?", new String[]{String.valueOf(id)});
        AppMetrics.recordSuccess("تم حذف المصروف");
    }

    public List<ExpenseRecord> recentExpenses(int limit) {
        List<ExpenseRecord> list = new ArrayList<>();
        try (Cursor c = getReadableDatabase().rawQuery(
                "SELECT id, category, amount, description, expense_date FROM expenses ORDER BY id DESC LIMIT ?",
                new String[]{String.valueOf(limit)}
        )) {
            while (c.moveToNext()) {
                list.add(new ExpenseRecord(
                        c.getLong(0),
                        safeString(c, 1),
                        safeString(c, 2),
                        safeString(c, 3),
                        safeString(c, 4)
                ));
            }
        }
        return list;
    }
    // endregion

    // region Settings
    public String getSetting(String key, String defaultValue) {
        try (Cursor c = getReadableDatabase().rawQuery(
                "SELECT setting_value FROM settings WHERE setting_key = ? LIMIT 1",
                new String[]{key}
        )) {
            return c.moveToFirst() ? safeString(c, 0) : defaultValue;
        }
    }

    public void setSetting(SQLiteDatabase db, String key, String value) {
        String now = currentTimestamp();
        db.execSQL(
                "INSERT INTO settings (setting_key, setting_value, updated_at) VALUES (?, ?, ?) "
                        + "ON CONFLICT(setting_key) DO UPDATE SET setting_value = excluded.setting_value, updated_at = excluded.updated_at",
                new Object[]{key, value, now}
        );
    }

    public Map<String, String> allSettings() {
        long start = AppMetrics.monotonicMs();
        Map<String, String> result = new LinkedHashMap<>(DEFAULT_SETTINGS);
        try (Cursor c = getReadableDatabase().rawQuery(
                "SELECT setting_key, setting_value FROM settings ORDER BY setting_key ASC",
                null
        )) {
            while (c.moveToNext()) {
                result.put(safeString(c, 0), safeString(c, 1));
            }
        }
        AppMetrics.recordSqliteRead(Math.max(0.0, AppMetrics.monotonicMs() - start));
        return result;
    }

    public SettingsData saveStoreSettings(String storeName, String currencySymbol, String printerPaperWidth, String freeInvoiceDeductStock) {
        String cleanName = requireNonEmpty(storeName, "يرجى إدخال اسم البقالة");
        String cleanCurrency = requireNonEmpty(currencySymbol, "يرجى إدخال رمز العملة");
        String cleanPaper = printerPaperWidth == null ? "" : printerPaperWidth.trim();
        if (!"58mm".equals(cleanPaper) && !"80mm".equals(cleanPaper)) {
            throw new IllegalArgumentException("عرض الورق يجب أن يكون 58mm أو 80mm");
        }
        String rawDeduct = freeInvoiceDeductStock == null ? "" : freeInvoiceDeductStock.trim();
        String cleanDeduct = ("1".equals(rawDeduct) || "true".equalsIgnoreCase(rawDeduct) || "نعم".equals(rawDeduct)) ? "1" : "0";

        long start = AppMetrics.monotonicMs();
        SQLiteDatabase db = getWritableDatabase();
        db.beginTransaction();
        try {
            setSetting(db, "store_name", cleanName);
            setSetting(db, "currency_symbol", cleanCurrency);
            setSetting(db, "printer_paper_width", cleanPaper);
            setSetting(db, "free_invoice_deduct_stock", cleanDeduct);
            db.setTransactionSuccessful();
        } finally {
            db.endTransaction();
        }
        double elapsed = Math.max(0.0, AppMetrics.monotonicMs() - start);
        AppMetrics.recordSqliteWrite(elapsed);
        AppMetrics.recordSuccess("تم حفظ إعدادات البقالة في SQLite");
        return new SettingsData(cleanName, cleanCurrency, cleanPaper, cleanDeduct, elapsed);
    }
    // endregion

    // region Legacy test_entries compatibility
    public SavedEntry insertEntry(String rawName) {
        String name = requireNonEmpty(rawName, "الرجاء إدخال اسم صحيح غير فارغ");
        String savedAt = currentTimestamp();
        long start = AppMetrics.monotonicMs();
        ContentValues cv = new ContentValues();
        cv.put("user_name", name);
        cv.put("saved_at", savedAt);
        long id = getWritableDatabase().insertOrThrow(TABLE_TEST_ENTRIES, null, cv);
        AppMetrics.recordSqliteWrite(Math.max(0.0, AppMetrics.monotonicMs() - start));
        AppMetrics.recordSuccess("تم حفظ السجل #" + id);
        return new SavedEntry(id, name, savedAt);
    }

    public List<SavedEntry> fetchEntries() {
        long start = AppMetrics.monotonicMs();
        List<SavedEntry> rows = new ArrayList<>();
        try (Cursor c = getReadableDatabase().rawQuery(
                "SELECT id, user_name, saved_at FROM " + TABLE_TEST_ENTRIES + " ORDER BY id DESC",
                null
        )) {
            while (c.moveToNext()) {
                rows.add(new SavedEntry(c.getLong(0), safeString(c, 1), safeString(c, 2)));
            }
        }
        AppMetrics.recordSqliteRead(Math.max(0.0, AppMetrics.monotonicMs() - start));
        return rows;
    }

    public int countEntries() {
        return (int) queryScalar(getReadableDatabase(), "SELECT COUNT(*) FROM " + TABLE_TEST_ENTRIES, null);
    }

    public void clearEntries() {
        getWritableDatabase().delete(TABLE_TEST_ENTRIES, null, null);
        AppMetrics.recordSuccess("تم مسح سجلات test_entries");
    }
    // endregion

    public SectionInfo sectionStatus(String sectionKey) {
        Map<String, Integer> counts = tableCounts();
        String key = sectionKey == null ? "items" : sectionKey;
        switch (key) {
            case "invoices":
                return new SectionInfo(
                        "الفواتير",
                        "فواتير البيع والشراء والفاتورة الحرة والسند السريع",
                        "جاهز — بنية SQLite متصلة",
                        Arrays.asList(
                                new TableStat("invoices", "رؤوس الفواتير", getCount(counts, "invoices")),
                                new TableStat("invoice_items", "بنود الفواتير", getCount(counts, "invoice_items"))
                        )
                );
            case "items":
                return new SectionInfo(
                        "الأصناف والمخزون",
                        "إدارة المواد الغذائية والأسعار والوحدات وتنبيهات النقص",
                        "نشط — إضافة وتعديل وحذف",
                        Collections.singletonList(new TableStat("items", "الأصناف المسجلة", getCount(counts, "items")))
                );
            case "customers":
                return new SectionInfo(
                        "العملاء",
                        "سجل العملاء وحد الائتمان وكشف الحساب والتحصيل",
                        "نشط — إضافة وتعديل وحذف",
                        Collections.singletonList(new TableStat("customers", "العملاء المسجلون", getCount(counts, "customers")))
                );
            case "suppliers":
                return new SectionInfo(
                        "الموردون",
                        "سجل الموردين وفواتير المشتريات وسندات الصرف",
                        "نشط — إضافة وتعديل وحذف",
                        Collections.singletonList(new TableStat("suppliers", "الموردون المسجلون", getCount(counts, "suppliers")))
                );
            case "accounts":
                return new SectionInfo(
                        "الحسابات",
                        "القيود المالية اليومية والمصروفات وسندات القبض والصرف",
                        "نشط — تسجيل وتعديل وحذف المصروفات",
                        Arrays.asList(
                                new TableStat("transactions", "الحركات المالية", getCount(counts, "transactions")),
                                new TableStat("payments", "السندات المالية", getCount(counts, "payments")),
                                new TableStat("expenses", "المصروفات", getCount(counts, "expenses"))
                        )
                );
            case "reports":
                return new SectionInfo(
                        "التقارير",
                        "تقارير المبيعات والمشتريات والأرباح والديون وحركة المخزون",
                        "متصل ببيانات SQLite",
                        Arrays.asList(
                                new TableStat("invoices", "الفواتير المتاحة للتقارير", getCount(counts, "invoices")),
                                new TableStat("transactions", "القيود المتاحة للتقارير", getCount(counts, "transactions")),
                                new TableStat("items", "الأصناف المتاحة للجرد", getCount(counts, "items"))
                        )
                );
            case "operations_log":
                return new SectionInfo(
                        "سجل العمليات",
                        "التدقيق الزمني لحركات البيع والشراء والسندات والمصروفات",
                        "متصل بقاعدة البيانات",
                        Arrays.asList(
                                new TableStat("transactions", "حركات سجل العمليات", getCount(counts, "transactions")),
                                new TableStat("database_version", "سجل ترقيات القاعدة", getCount(counts, "database_version"))
                        )
                );
            case "backup":
                return new SectionInfo(
                        "النسخ الاحتياطي",
                        "حفظ نسخة محلية والتحقق من سلامة قاعدة البيانات",
                        "جاهز للفحص الآمن",
                        Arrays.asList(
                                new TableStat("database_version", "إصدار قاعدة البيانات", schemaVersion()),
                                new TableStat("settings", "إعدادات النظام", getCount(counts, "settings")),
                                new TableStat("test_entries", "السجلات المحفوظة السابقة", getCount(counts, "test_entries"))
                        )
                );
            default:
                return new SectionInfo(
                        "القسم",
                        "بنية قاعدة البيانات جاهزة في SQLite",
                        "نشط",
                        Collections.singletonList(new TableStat("settings", "الإعدادات", getCount(counts, "settings")))
                );
        }
    }

    private int getCount(Map<String, Integer> counts, String key) {
        Integer value = counts.get(key);
        return value == null ? 0 : value;
    }

    private String requireNonEmpty(String raw, String errorMessage) {
        String clean = raw == null ? "" : raw.trim();
        if (clean.isEmpty()) {
            throw new IllegalArgumentException(errorMessage);
        }
        return clean;
    }

    private long queryScalar(SQLiteDatabase db, String sql, String[] args) {
        try (Cursor c = db.rawQuery(sql, args)) {
            return c.moveToFirst() ? c.getLong(0) : 0L;
        }
    }

    private String querySingleString(SQLiteDatabase db, String sql, String[] args) {
        try (Cursor c = db.rawQuery(sql, args)) {
            return c.moveToFirst() ? safeString(c, 0) : null;
        }
    }

    private String safeString(Cursor c, int index) {
        return c.isNull(index) ? "" : c.getString(index);
    }
}
