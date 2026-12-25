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
                "json = Java::org.json.JSONObject.new\n" +
                "json.put('api', 30)\n" +
                "parsed_json = Java::org.json.JSONObject.new(json.toString)\n" +
                "raise 'Android org.json parse/serialize failed' unless parsed_json.getInt('api') == 30\n" +
                "raise 'Java bridge failed' unless java.lang.String.new('Android11').toString == 'Android11'\n" +
                "db = DatabaseManager.new(ANDROID_INSTRUMENTATION_CONTEXT)\n" +
                "integrity = db.integrity_check\n" +
                "raise \"SQLite integrity failed: #{integrity.inspect}\" unless integrity[:ok]\n" +
                "item = db.add_quick_item(name: 'CI Android11 Item', unit: 'حبة', sale_price: '123.45', stock_qty: '2')\n" +
                "raise 'SQLite item insert/read failed' unless db.recent_items(100).any? { |row| row['name'] == item[:name] }\n" +
                "customer = db.add_quick_customer(name: 'CI Android11 Customer', phone: '771234567')\n" +
                "raise 'SQLite customer insert/read failed' unless db.recent_customers(100).any? { |row| row['name'] == customer[:name] }\n" +
                "expense = db.add_quick_expense(category: 'CI Android11 Expense', amount: '45.67', description: 'instrumentation')\n" +
                "raise 'SQLite expense insert/read failed' unless db.recent_expenses(100).any? { |row| row['category'] == expense[:category] }\n" +
                "db.save_store_settings(store_name: 'CI Android11 Store', currency_symbol: 'ر.ي', printer_paper_width: '80mm', free_invoice_deduct_stock: '1')\n" +
                "raise 'SQLite settings update/read failed' unless db.get_setting('store_name') == 'CI Android11 Store'\n" +
                "raise 'SQLite integrity failed after CRUD' unless db.integrity_check[:ok]\n" +
                "'ANDROID_API30_JRUBY_SQLITE_CRUD_OK'"
        );

        assertEquals("ANDROID_API30_JRUBY_SQLITE_CRUD_OK", String.valueOf(result));
    }
}
