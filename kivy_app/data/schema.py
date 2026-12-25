"""Non-destructive SQLite schema & migrations (v1 -> v2 -> v3).

Preserves 100% compatibility with the existing database file
`ruboto_android11_test.db` (all 11 v2 tables, columns, and constraints).
"""

import sqlite3
from datetime import datetime

DB_NAME = "ruboto_android11_test.db"
SCHEMA_VERSION = 3

SUPPORTED_UNITS = (
    "حبة",
    "كرتون",
    "شدة",
    "دزن",
    "كيس",
    "نصف كيس",
    "نص",
    "دزة",
)

REQUIRED_TABLES = (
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
    "database_version",
    "idempotency_keys",
    "cash_entries",
)

DEFAULT_SETTINGS = {
    "store_name": "بقالة العزي للمواد الغذائية",
    "currency_symbol": "ر.ي",
    "printer_paper_width": "80mm",
    "printer_name": "",
    "printer_mac": "",
    "free_invoice_deduct_stock": "0",
    "next_invoice_seq": "1",
    "next_payment_seq": "1",
    "next_cash_seq": "1",
    "pin_hash": "",
}


def now_timestamp() -> str:
    return datetime.now().strftime("%Y-%m-%d %H:%M:%S")


def apply_migrations(conn: sqlite3.Connection) -> None:
    """Create or upgrade schema non-destructively inside a transaction."""
    conn.execute("PRAGMA foreign_keys = ON")
    current_version = conn.execute("PRAGMA user_version").fetchone()[0]

    with conn:
        _create_v1_tables(conn)
        if current_version < 2:
            _create_v2_tables_and_indexes(conn)
        else:
            # Always guarantee every table/index exists safely via IF NOT EXISTS.
            _create_v2_tables_and_indexes(conn)

        _create_v3_tables_and_indexes(conn)
        _seed_defaults(conn)
        if current_version < SCHEMA_VERSION:
            conn.execute(f"PRAGMA user_version = {SCHEMA_VERSION}")


def _create_v1_tables(conn: sqlite3.Connection) -> None:
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS test_entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            user_name TEXT NOT NULL,
            saved_at TEXT NOT NULL
        )
        """
    )


def _create_v2_tables_and_indexes(conn: sqlite3.Connection) -> None:
    conn.execute(
        """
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
        """
    )
    conn.execute(
        """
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
        """
    )
    conn.execute(
        """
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
        """
    )
    conn.execute(
        """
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
        """
    )
    conn.execute(
        """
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
        """
    )
    conn.execute(
        """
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
        """
    )
    conn.execute(
        """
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
        """
    )
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS expenses (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            category TEXT NOT NULL,
            amount TEXT NOT NULL,
            description TEXT,
            expense_date TEXT NOT NULL,
            created_at TEXT NOT NULL
        )
        """
    )
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS settings (
            setting_key TEXT PRIMARY KEY,
            setting_value TEXT NOT NULL,
            updated_at TEXT NOT NULL
        )
        """
    )
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS database_version (
            version INTEGER PRIMARY KEY,
            description TEXT NOT NULL,
            applied_at TEXT NOT NULL
        )
        """
    )

    for sql in (
        "CREATE INDEX IF NOT EXISTS idx_items_name ON items(name)",
        "CREATE INDEX IF NOT EXISTS idx_customers_name ON customers(name)",
        "CREATE INDEX IF NOT EXISTS idx_suppliers_name ON suppliers(name)",
        "CREATE INDEX IF NOT EXISTS idx_invoices_number_date ON invoices(invoice_number, invoice_date)",
        "CREATE INDEX IF NOT EXISTS idx_invoice_items_invoice ON invoice_items(invoice_id)",
        "CREATE INDEX IF NOT EXISTS idx_transactions_party_date ON transactions(party_type, party_id, tx_date)",
        "CREATE INDEX IF NOT EXISTS idx_payments_party_date ON payments(party_type, payment_date)",
        "CREATE INDEX IF NOT EXISTS idx_expenses_date ON expenses(expense_date)",
    ):
        conn.execute(sql)


def _create_v3_tables_and_indexes(conn: sqlite3.Connection) -> None:
    """Add idempotency protection and cash drawer ledger without touching v2 data."""
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS idempotency_keys (
            token TEXT PRIMARY KEY,
            operation TEXT NOT NULL,
            entity_id INTEGER,
            created_at TEXT NOT NULL
        )
        """
    )
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS cash_entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            entry_number TEXT NOT NULL UNIQUE,
            entry_type TEXT NOT NULL CHECK (entry_type IN ('opening','inflow','outflow')),
            source_type TEXT NOT NULL CHECK (source_type IN ('sale','purchase','customer_payment','supplier_payment','expense','manual','free')),
            source_id INTEGER,
            amount TEXT NOT NULL,
            description TEXT NOT NULL,
            entry_date TEXT NOT NULL,
            created_at TEXT NOT NULL
        )
        """
    )
    conn.execute(
        "CREATE INDEX IF NOT EXISTS idx_cash_entries_date ON cash_entries(entry_date)"
    )


def _seed_defaults(conn: sqlite3.Connection) -> None:
    now = now_timestamp()
    for key, value in DEFAULT_SETTINGS.items():
        conn.execute(
            "INSERT OR IGNORE INTO settings (setting_key, setting_value, updated_at) VALUES (?, ?, ?)",
            (key, value, now),
        )
    conn.execute(
        "INSERT OR IGNORE INTO database_version (version, description, applied_at) VALUES (?, ?, ?)",
        (1, "المرحلة الأولى: جدول السجلات الأساسية test_entries", now),
    )
    conn.execute(
        "INSERT OR IGNORE INTO database_version (version, description, applied_at) VALUES (?, ?, ?)",
        (2, "المرحلة الثانية: جداول الأصناف والعملاء والموردين والفواتير والمالية (11 جدولاً)", now),
    )
    conn.execute(
        "INSERT OR IGNORE INTO database_version (version, description, applied_at) VALUES (?, ?, ?)",
        (3, "المرحلة الثالثة (Python/Kivy): حماية عدم التكرار idempotency_keys وحركة الصندوق cash_entries", now),
    )
