package com.ruboto.android11.test;

import android.content.Context;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.ruboto.JRubyAdapter;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

@RunWith(AndroidJUnit4.class)
public class Android11RubySqliteInstrumentedTest {

    @Test
    public void jrubyExecutesJsonJavaInteropAndRealAndroidSqliteCrud() {
        Context context = InstrumentationRegistry.getInstrumentation()
                .getTargetContext().getApplicationContext();

        assertTrue("JRuby must initialize inside Android API 30", JRubyAdapter.setUpJRuby(context));
        JRubyAdapter.put("ANDROID_INSTRUMENTATION_CONTEXT", context);

        Object result = JRubyAdapter.runScriptlet(
                "require 'database_manager'\n" +
                "tag = Time.now.to_i.to_s\n" +
                "json = Java::org.json.JSONObject.new\n" +
                "json.put('api', 30)\n" +
                "parsed_json = Java::org.json.JSONObject.new(json.toString)\n" +
                "raise 'Android org.json parse/serialize failed' unless parsed_json.getInt('api') == 30\n" +
                "raise 'Java bridge failed' unless java.lang.String.new('Android11').toString == 'Android11'\n" +
                "db = DatabaseManager.new(ANDROID_INSTRUMENTATION_CONTEXT)\n" +
                "integrity = db.integrity_check\n" +
                "raise \"SQLite integrity failed: #{integrity.inspect}\" unless integrity[:ok]\n" +
                "raise 'Missing required tables' unless DatabaseManager::REQUIRED_TABLES.size == 11\n" +
                "DatabaseManager::REQUIRED_TABLES.each { |t| raise \"Table missing: #{t}\" unless db.table_exists?(t) }\n" +
                "item_name = \"CI Android11 Item #{tag}\"\n" +
                "cust_name = \"CI Android11 Customer #{tag}\"\n" +
                "exp_cat = \"CI Android11 Expense #{tag}\"\n" +
                "item = db.add_quick_item(name: item_name, unit: 'حبة', sale_price: '123.45', stock_qty: '2')\n" +
                "customer = db.add_quick_customer(name: cust_name, phone: '771234567')\n" +
                "expense = db.add_quick_expense(category: exp_cat, amount: '45.67', description: 'instrumentation')\n" +
                "store_updated = \"CI Android11 Store #{tag}\"\n" +
                "db.save_store_settings(store_name: store_updated, currency_symbol: 'ر.ي', printer_paper_width: '80mm', free_invoice_deduct_stock: '1')\n" +
                "db.close\n" +
                "# Re-open SQLite to confirm persistence across restarts\n" +
                "db2 = DatabaseManager.new(ANDROID_INSTRUMENTATION_CONTEXT)\n" +
                "raise 'SQLite item insert/persist failed' unless db2.recent_items(100).any? { |row| row['name'] == item[:name] }\n" +
                "raise 'SQLite customer insert/persist failed' unless db2.recent_customers(100).any? { |row| row['name'] == customer[:name] }\n" +
                "raise 'SQLite expense insert/persist failed' unless db2.recent_expenses(100).any? { |row| row['category'] == expense[:category] }\n" +
                "raise 'SQLite settings update/persist failed' unless db2.get_setting('store_name') == store_updated\n" +
                "raise 'SQLite integrity failed after CRUD' unless db2.integrity_check[:ok]\n" +
                "db2.close\n" +
                "'ANDROID_API30_JRUBY_SQLITE_CRUD_OK'"
        );

        assertEquals("ANDROID_API30_JRUBY_SQLITE_CRUD_OK", String.valueOf(result));
    }
}
