package com.ruboto.android11.test;

import android.content.Context;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;

import com.ruboto.android11.test.core.RuntimeSelfCheck;
import com.ruboto.android11.test.data.DatabaseManager;
import com.ruboto.android11.test.data.Models.CustomerRecord;
import com.ruboto.android11.test.data.Models.ExpenseRecord;
import com.ruboto.android11.test.data.Models.IntegrityReport;
import com.ruboto.android11.test.data.Models.ItemRecord;
import com.ruboto.android11.test.data.Models.SavedEntry;
import com.ruboto.android11.test.data.Models.SettingsData;
import com.ruboto.android11.test.data.Models.SupplierRecord;

import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.List;
import java.util.Map;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

/**
 * Real Android 11 (API 30) instrumented verification for pure Java SQLite CRUD,
 * non-destructive schema compatibility, settings persistence, and self-checks.
 */
@RunWith(AndroidJUnit4.class)
public class Android11JavaSqliteInstrumentedTest {

    @Test
    public void verifiesSchemaAllTablesCrudAndPersistence() {
        Context context = InstrumentationRegistry.getInstrumentation().getTargetContext();
        assertEquals("com.ruboto.android11.test", context.getPackageName());

        DatabaseManager db = DatabaseManager.getInstance(context);
        db.initializeAndVerify();

        IntegrityReport integrity = db.integrityCheck();
        assertTrue("SQLite integrity check must succeed: " + integrity.quickCheck, integrity.ok);
        assertEquals("ok", integrity.quickCheck.toLowerCase());
        assertTrue("All 11 required tables must exist", integrity.missingTables.isEmpty());
        assertTrue("Foreign keys must be enabled", integrity.foreignKeysEnabled);
        assertTrue("Schema version must be >= 2", integrity.schemaVersion >= 2);

        String tag = String.valueOf(System.currentTimeMillis());

        // Items create / update / read / delete
        ItemRecord item = db.addQuickItem("صنف اختبار " + tag, "كرتون", "150.5", "12");
        ItemRecord updatedItem = db.updateItem(item.id, "صنف محدث " + tag, "حبة", "20.25", "5");
        assertEquals("20.25", updatedItem.salePrice);
        boolean foundItem = false;
        for (ItemRecord row : db.recentItems(50)) {
            if (row.id == item.id && ("صنف محدث " + tag).equals(row.name)) {
                foundItem = true;
                break;
            }
        }
        assertTrue("Updated item must persist in SQLite", foundItem);
        db.deleteItem(item.id);

        // Customers CRUD
        CustomerRecord customer = db.addQuickCustomer("عميل اختبار " + tag, "770001122");
        CustomerRecord updatedCustomer = db.updateCustomer(customer.id, "عميل محدث " + tag, "771112233");
        assertEquals("771112233", updatedCustomer.phone);
        db.deleteCustomer(customer.id);

        // Suppliers CRUD
        SupplierRecord supplier = db.addQuickSupplier("مورد اختبار " + tag, "730001122");
        SupplierRecord updatedSupplier = db.updateSupplier(supplier.id, "مورد محدث " + tag, "731112233");
        assertEquals("731112233", updatedSupplier.phone);
        db.deleteSupplier(supplier.id);

        // Expenses CRUD
        ExpenseRecord expense = db.addQuickExpense("كهرباء " + tag, "1250.75", "فاتورة شهرية");
        ExpenseRecord updatedExpense = db.updateExpense(expense.id, "كهرباء محدث " + tag, "1300.00", "تعديل");
        assertEquals("1300.00", updatedExpense.amount);
        db.deleteExpense(expense.id);

        // Settings round-trip (restore previous values afterwards)
        Map<String, String> before = db.allSettings();
        String prevName = before.getOrDefault("store_name", "بقالة العزي للمواد الغذائية");
        String prevCurrency = before.getOrDefault("currency_symbol", "ر.ي");
        String prevPaper = before.getOrDefault("printer_paper_width", "80mm");
        String prevDeduct = before.getOrDefault("free_invoice_deduct_stock", "1");
        try {
            SettingsData saved = db.saveStoreSettings("بقالة اختبار " + tag, "ر.س", "58mm", "0");
            assertEquals("58mm", saved.printerPaperWidth);
            assertEquals("0", db.getSetting("free_invoice_deduct_stock", "1"));
        } finally {
            db.saveStoreSettings(prevName, prevCurrency, prevPaper, prevDeduct);
        }

        // Legacy test_entries read & insert check (non-destructive)
        int countBefore = db.countEntries();
        SavedEntry entry = db.insertEntry("اختبار توافق " + tag);
        List<SavedEntry> entries = db.fetchEntries();
        assertTrue(entries.size() >= countBefore + 1);
        assertEquals("اختبار توافق " + tag, entry.userName);

        // Runtime self-check
        RuntimeSelfCheck.Report report = RuntimeSelfCheck.runAll(db.countEntries());
        assertEquals(report.total, report.passed);
    }
}
