package com.ruboto.android11.test.data;

import java.util.List;

/**
 * Immutable data models for SQLite records and UI state.
 */
public final class Models {

    private Models() {
    }

    public static final class ItemRecord {
        public final long id;
        public final String name;
        public final String unit;
        public final String costPrice;
        public final String salePrice;
        public final String stockQty;
        public final String minStockQty;
        public final String notes;

        public ItemRecord(long id, String name, String unit, String costPrice, String salePrice, String stockQty, String minStockQty, String notes) {
            this.id = id;
            this.name = name;
            this.unit = unit;
            this.costPrice = costPrice;
            this.salePrice = salePrice;
            this.stockQty = stockQty;
            this.minStockQty = minStockQty;
            this.notes = notes;
        }
    }

    public static final class CustomerRecord {
        public final long id;
        public final String name;
        public final String phone;
        public final String address;
        public final String currentBalance;
        public final String notes;

        public CustomerRecord(long id, String name, String phone, String address, String currentBalance, String notes) {
            this.id = id;
            this.name = name;
            this.phone = phone;
            this.address = address;
            this.currentBalance = currentBalance;
            this.notes = notes;
        }
    }

    public static final class SupplierRecord {
        public final long id;
        public final String name;
        public final String phone;
        public final String address;
        public final String currentBalance;
        public final String notes;

        public SupplierRecord(long id, String name, String phone, String address, String currentBalance, String notes) {
            this.id = id;
            this.name = name;
            this.phone = phone;
            this.address = address;
            this.currentBalance = currentBalance;
            this.notes = notes;
        }
    }

    public static final class ExpenseRecord {
        public final long id;
        public final String category;
        public final String amount;
        public final String description;
        public final String expenseDate;

        public ExpenseRecord(long id, String category, String amount, String description, String expenseDate) {
            this.id = id;
            this.category = category;
            this.amount = amount;
            this.description = description;
            this.expenseDate = expenseDate;
        }
    }

    public static final class SavedEntry {
        public final long id;
        public final String userName;
        public final String savedAt;

        public SavedEntry(long id, String userName, String savedAt) {
            this.id = id;
            this.userName = userName;
            this.savedAt = savedAt;
        }
    }

    public static final class DashboardSummary {
        public final int items;
        public final int customers;
        public final int suppliers;
        public final int invoices;
        public final int expenses;

        public DashboardSummary(int items, int customers, int suppliers, int invoices, int expenses) {
            this.items = items;
            this.customers = customers;
            this.suppliers = suppliers;
            this.invoices = invoices;
            this.expenses = expenses;
        }
    }

    public static final class IntegrityReport {
        public final boolean ok;
        public final String quickCheck;
        public final List<String> missingTables;
        public final int schemaVersion;
        public final boolean foreignKeysEnabled;
        public final double elapsedMs;

        public IntegrityReport(boolean ok, String quickCheck, List<String> missingTables, int schemaVersion, boolean foreignKeysEnabled, double elapsedMs) {
            this.ok = ok;
            this.quickCheck = quickCheck;
            this.missingTables = missingTables;
            this.schemaVersion = schemaVersion;
            this.foreignKeysEnabled = foreignKeysEnabled;
            this.elapsedMs = elapsedMs;
        }
    }

    public static final class TableStat {
        public final String name;
        public final String label;
        public final int count;

        public TableStat(String name, String label, int count) {
            this.name = name;
            this.label = label;
            this.count = count;
        }
    }

    public static final class SectionInfo {
        public final String title;
        public final String subtitle;
        public final String phase;
        public final List<TableStat> tables;

        public SectionInfo(String title, String subtitle, String phase, List<TableStat> tables) {
            this.title = title;
            this.subtitle = subtitle;
            this.phase = phase;
            this.tables = tables;
        }
    }

    public static final class DisplayRow {
        public final long id;
        public final String title;
        public final String subtitle;
        public final String badge;
        public final String kind;
        public final Object payload;

        public DisplayRow(long id, String title, String subtitle, String badge, String kind, Object payload) {
            this.id = id;
            this.title = title;
            this.subtitle = subtitle;
            this.badge = badge;
            this.kind = kind;
            this.payload = payload;
        }
    }

    public static final class SettingsData {
        public final String storeName;
        public final String currencySymbol;
        public final String printerPaperWidth;
        public final String freeInvoiceDeductStock;
        public final double elapsedMs;

        public SettingsData(String storeName, String currencySymbol, String printerPaperWidth, String freeInvoiceDeductStock, double elapsedMs) {
            this.storeName = storeName;
            this.currencySymbol = currencySymbol;
            this.printerPaperWidth = printerPaperWidth;
            this.freeInvoiceDeductStock = freeInvoiceDeductStock;
            this.elapsedMs = elapsedMs;
        }
    }
}
