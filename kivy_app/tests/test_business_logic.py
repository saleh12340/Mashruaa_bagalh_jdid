"""Comprehensive unit & integration tests for بقالة العزي Python/Kivy core.

Covers every accounting rule, non-destructive migration, Decimal precision,
idempotency (duplicate prevention), backup/restore, PBKDF2 security, and
persistence across closing & reopening SQLite.
"""

import os
import sqlite3
import tempfile
import unittest
from pathlib import Path

from kivy_app.core.money import format_money, money_str, parse_decimal, qty_str
from kivy_app.core.security import hash_secret, verify_secret
from kivy_app.data.database import Database
from kivy_app.data.repository import GroceryRepository
from kivy_app.data.schema import DB_NAME, REQUIRED_TABLES, SCHEMA_VERSION, SUPPORTED_UNITS
from kivy_app.services.export_print import format_invoice_text


class AlIzziBusinessLogicTest(unittest.TestCase):
    def setUp(self):
        self.tmp_dir = tempfile.TemporaryDirectory()
        self.db_path = os.path.join(self.tmp_dir.name, DB_NAME)
        self.backup_dir = os.path.join(self.tmp_dir.name, "backups")
        self.db = Database(self.db_path)
        self.repo = GroceryRepository(self.db)

    def tearDown(self):
        self.db.close()
        self.tmp_dir.cleanup()

    def test_exact_decimal_and_arabic_digits(self):
        a = parse_decimal("٠.١٠", "مبلغ")
        b = parse_decimal("٠.٢٠", "مبلغ")
        self.assertEqual(money_str(a + b), "0.30")
        self.assertEqual(qty_str("٢.٥٠٠"), "2.5")
        self.assertEqual(format_money("١٢٥٠.٥", "ر.ي"), "1250.50 ر.ي")
        with self.assertRaises(ValueError):
            parse_decimal("-10", "السعر")
        with self.assertRaises(ValueError):
            parse_decimal("0", "الكمية", allow_zero=False)
        with self.assertRaises(ValueError):
            parse_decimal("abc", "المبلغ")

    def test_non_destructive_migration_from_legacy_v1_database(self):
        legacy_path = os.path.join(self.tmp_dir.name, "legacy.db")
        raw = sqlite3.connect(legacy_path)
        raw.execute(
            "CREATE TABLE test_entries (id INTEGER PRIMARY KEY AUTOINCREMENT, user_name TEXT NOT NULL, saved_at TEXT NOT NULL)"
        )
        raw.execute(
            "INSERT INTO test_entries (user_name, saved_at) VALUES (?, ?)",
            ("عميل سابق محفوظ", "2026-01-01 10:00:00"),
        )
        raw.execute("PRAGMA user_version = 1")
        raw.commit()
        raw.close()

        migrated = Database(legacy_path)
        try:
            report = migrated.integrity_check()
            self.assertTrue(report["ok"])
            self.assertEqual(report["schema_version"], SCHEMA_VERSION)
            self.assertEqual(report["missing_tables"], [])
            for tbl in REQUIRED_TABLES:
                self.assertIn(tbl, report["table_counts"])
            with migrated.read() as conn:
                row = conn.execute("SELECT user_name FROM test_entries").fetchone()
                self.assertEqual(row[0], "عميل سابق محفوظ")
        finally:
            migrated.close()

    def test_items_crud_units_and_validation(self):
        self.assertEqual(len(SUPPORTED_UNITS), 8)
        item = self.repo.add_item("سكر أبيض", "كيس", "4000", "4500", "10", "3")
        self.assertEqual(item["stock_qty"], "10")
        self.assertEqual(len(self.repo.list_items(search="سكر")), 1)

        with self.assertRaises(ValueError):
            self.repo.add_item("سكر أبيض", "كيس", "4000", "4500", "1")

        updated = self.repo.update_item(item["id"], "سكر أبيض 5ك", "كيس", "4100", "4600", "2", "3")
        self.assertEqual(updated["sale_price"], "4600.00")
        self.assertEqual(len(self.repo.low_stock_items()), 1)

        adjusted = self.repo.adjust_stock(item["id"], "5", "جرد")
        self.assertEqual(adjusted["stock_qty"], "7")

    def test_accounting_rules_purchase_sale_free_and_idempotency(self):
        item = self.repo.add_item("أرز بسمتي", "كيس", "5000", "6000", "10", "2")
        cust = self.repo.add_customer("أحمد علي", "771234567")
        sup = self.repo.add_supplier("شركة الخير", "731234567")

        # 1) Purchase invoice increases stock & supplier payable (credit).
        p_token = self.repo.new_request_token()
        p_inv = self.repo.create_invoice(
            invoice_type="purchase",
            payment_method="credit",
            supplier_id=sup["id"],
            lines=[{"item_id": item["id"], "item_name": item["name"], "unit": item["unit"], "quantity": "5", "unit_price": "5000"}],
            request_token=p_token,
        )
        self.assertEqual(p_inv["total_amount"], "25000.00")
        self.assertEqual(self.repo.list_items(search="أرز")[0]["stock_qty"], "15")
        self.assertEqual(self.repo.list_suppliers(search="الخير")[0]["current_balance"], "25000.00")

        # Duplicate purchase submission with same token MUST be rejected!
        with self.assertRaises(ValueError):
            self.repo.create_invoice(
                invoice_type="purchase",
                payment_method="credit",
                supplier_id=sup["id"],
                lines=[{"item_id": item["id"], "item_name": item["name"], "unit": item["unit"], "quantity": "5", "unit_price": "5000"}],
                request_token=p_token,
            )
        # Stock must stay strictly 15 (not 20).
        self.assertEqual(self.repo.list_items(search="أرز")[0]["stock_qty"], "15")

        # 2) Normal sale invoice (partial payment) deducts stock, updates customer debt & cash drawer.
        s_inv = self.repo.create_invoice(
            invoice_type="sale",
            payment_method="partial",
            customer_id=cust["id"],
            paid_amount="10000",
            lines=[{"item_id": item["id"], "item_name": item["name"], "unit": item["unit"], "quantity": "3", "unit_price": "6000"}],
            request_token=self.repo.new_request_token(),
        )
        self.assertEqual(s_inv["total_amount"], "18000.00")
        self.assertEqual(s_inv["remaining_amount"], "8000.00")
        self.assertEqual(self.repo.list_items(search="أرز")[0]["stock_qty"], "12")
        self.assertEqual(self.repo.list_customers(search="أحمد")[0]["current_balance"], "8000.00")
        self.assertEqual(self.repo.cash_summary()["balance"], "10000.00")

        # 3) Free sale invoice MUST NOT deduct stock!
        f_inv = self.repo.create_invoice(
            invoice_type="free",
            payment_method="cash",
            customer_id=cust["id"],
            lines=[{"item_id": item["id"], "item_name": item["name"], "unit": item["unit"], "quantity": "2", "unit_price": "6000"}],
            request_token=self.repo.new_request_token(),
        )
        self.assertEqual(f_inv["deduct_stock"], 0)
        self.assertEqual(self.repo.list_items(search="أرز")[0]["stock_qty"], "12")  # unchanged!
        self.assertEqual(self.repo.cash_summary()["balance"], "22000.00")

        # 4) Customer receipt & supplier disbursement & expense.
        self.repo.record_customer_payment(cust["id"], "3000", request_token=self.repo.new_request_token())
        self.assertEqual(self.repo.list_customers(search="أحمد")[0]["current_balance"], "5000.00")
        self.repo.record_supplier_payment(sup["id"], "5000", request_token=self.repo.new_request_token())
        self.assertEqual(self.repo.list_suppliers(search="الخير")[0]["current_balance"], "20000.00")
        self.repo.add_expense("كهرباء", "2000", "شهر ديسمبر", request_token=self.repo.new_request_token())
        # Cash = 22000 + 3000 - 5000 - 2000 = 18000.00
        self.assertEqual(self.repo.cash_summary()["balance"], "18000.00")

        # Debts & reports & receipt text check.
        debts = self.repo.debts_summary()
        self.assertEqual(debts["total_receivable"], "5000.00")
        self.assertEqual(debts["total_payable"], "20000.00")
        rep = self.repo.financial_report()
        self.assertEqual(rep["total_sales"], "18000.00")
        self.assertEqual(rep["total_free_sales"], "12000.00")
        self.assertEqual(rep["total_purchases"], "25000.00")
        self.assertEqual(rep["total_expenses"], "2000.00")
        receipt = format_invoice_text(s_inv, self.repo.all_settings())
        self.assertIn("بقالة العزي", receipt)
        self.assertIn(s_inv["invoice_number"], receipt)

    def test_persistence_across_restart_and_backup_restore(self):
        item = self.repo.add_item("زيت طبخ", "حبة", "1500", "1800", "20")
        backup_path = self.db.backup_to_directory(self.backup_dir)
        self.assertTrue(os.path.isfile(backup_path))

        # Mutate after backup then restore.
        self.repo.update_item(item["id"], "زيت طبخ معدل", "حبة", "1500", "1900", "5")
        self.assertEqual(self.repo.list_items(search="زيت")[0]["stock_qty"], "5")

        # Reject corrupted backup file.
        bad_file = os.path.join(self.backup_dir, "corrupt.db")
        Path(bad_file).write_bytes(b"not a sqlite database")
        with self.assertRaises(ValueError):
            self.db.restore_from_file(bad_file, self.backup_dir)

        # Restore valid backup and reopen DB connection to verify persistence.
        self.db.restore_from_file(backup_path, self.backup_dir)
        self.db.close()

        reopened = Database(self.db_path)
        reopened_repo = GroceryRepository(reopened)
        try:
            restored = reopened_repo.list_items(search="زيت")[0]
            self.assertEqual(restored["name"], "زيت طبخ")
            self.assertEqual(restored["stock_qty"], "20")
        finally:
            reopened.close()
        self.db = Database(self.db_path)
        self.repo = GroceryRepository(self.db)

    def test_pin_hashing_is_salted_and_never_plaintext(self):
        self.assertFalse(self.repo.has_pin())
        self.repo.set_pin("1234")
        self.assertTrue(self.repo.has_pin())
        stored = self.repo.get_setting("pin_hash")
        self.assertNotIn("1234", stored)
        self.assertTrue(stored.startswith("pbkdf2_sha256$"))
        self.assertTrue(self.repo.verify_pin("1234"))
        self.assertFalse(self.repo.verify_pin("9999"))
        h1 = hash_secret("5678")
        h2 = hash_secret("5678")
        self.assertNotEqual(h1, h2)
        self.assertTrue(verify_secret("5678", h1))

    def test_quick_search_and_no_negative_stock_on_sale(self):
        item = self.repo.add_item("حليب بودرة", "كرتون", "8000", "9500", "2")
        self.repo.add_customer("خالد محمد")
        self.repo.add_supplier("مؤسسة النور")

        with self.assertRaises(ValueError):
            self.repo.create_invoice(
                invoice_type="sale",
                payment_method="cash",
                lines=[{"item_id": item["id"], "item_name": item["name"], "unit": item["unit"], "quantity": "5", "unit_price": "9500"}],
            )
        # Stock must remain untouched after rolled-back transaction!
        self.assertEqual(self.repo.list_items(search="حليب")[0]["stock_qty"], "2")

        res = self.repo.quick_search("م")
        self.assertTrue(len(res["customers"]) >= 1 or len(res["suppliers"]) >= 1)

    def test_no_html_or_webview_assets(self):
        root = Path("kivy_app")
        for p in root.rglob("*"):
            if p.is_file():
                self.assertNotIn(p.suffix.lower(), {".html", ".htm", ".css", ".js"})


if __name__ == "__main__":
    unittest.main()
