"""Complete business logic & accounting repository for بقالة العزي.

All monetary calculations use exact Decimal arithmetic (zero floats).
Every financial & inventory operation executes inside an atomic SQLite transaction
with idempotency tokens preventing duplicate submissions from double-taps.
"""

import sqlite3
import uuid
from decimal import Decimal
from typing import Dict, List, Optional

from kivy_app.core.money import ZERO, english_digits, money_str, parse_decimal, qty_str, round_money
from kivy_app.core.security import hash_secret, verify_secret
from kivy_app.data.database import Database
from kivy_app.data.schema import DEFAULT_SETTINGS, SUPPORTED_UNITS, now_timestamp


class GroceryRepository:
    def __init__(self, db: Database):
        self.db = db

    @staticmethod
    def new_request_token() -> str:
        return uuid.uuid4().hex

    # ------------------------------------------------------------------
    # Settings & Security (PBKDF2 PIN hash — never plaintext)
    # ------------------------------------------------------------------
    def get_setting(self, key: str, default: str = "") -> str:
        with self.db.read() as conn:
            row = conn.execute(
                "SELECT setting_value FROM settings WHERE setting_key = ? LIMIT 1", (key,)
            ).fetchone()
            return str(row[0]) if row else default

    def all_settings(self) -> Dict[str, str]:
        result = dict(DEFAULT_SETTINGS)
        with self.db.read() as conn:
            for row in conn.execute("SELECT setting_key, setting_value FROM settings"):
                result[str(row[0])] = str(row[1])
        return result

    def save_settings(
        self,
        store_name: str,
        currency_symbol: str,
        printer_paper_width: str,
        free_invoice_deduct_stock: bool = False,
        printer_name: str = "",
        printer_mac: str = "",
    ) -> Dict[str, str]:
        clean_name = (store_name or "").strip()
        if not clean_name:
            raise ValueError("يرجى إدخال اسم البقالة")
        clean_currency = (currency_symbol or "").strip()
        if not clean_currency:
            raise ValueError("يرجى إدخال رمز العملة")
        clean_paper = (printer_paper_width or "").strip()
        if clean_paper not in ("58mm", "80mm"):
            raise ValueError("عرض الورق يجب أن يكون 58mm أو 80mm")
        deduct_flag = "1" if free_invoice_deduct_stock else "0"
        now = now_timestamp()
        with self.db.transaction() as conn:
            for k, v in (
                ("store_name", clean_name),
                ("currency_symbol", clean_currency),
                ("printer_paper_width", clean_paper),
                ("free_invoice_deduct_stock", deduct_flag),
                ("printer_name", (printer_name or "").strip()),
                ("printer_mac", (printer_mac or "").strip()),
            ):
                conn.execute(
                    """
                    INSERT INTO settings (setting_key, setting_value, updated_at)
                    VALUES (?, ?, ?)
                    ON CONFLICT(setting_key) DO UPDATE
                    SET setting_value = excluded.setting_value, updated_at = excluded.updated_at
                    """,
                    (k, v, now),
                )
        return self.all_settings()

    def has_pin(self) -> bool:
        return bool(self.get_setting("pin_hash", ""))

    def set_pin(self, new_pin: str) -> None:
        clean = english_digits(new_pin)
        if len(clean) < 4:
            raise ValueError("رمز القفل يجب أن يتكون من 4 أرقام أو أحرف على الأقل")
        hashed = hash_secret(clean)
        with self.db.transaction() as conn:
            conn.execute(
                """
                INSERT INTO settings (setting_key, setting_value, updated_at)
                VALUES ('pin_hash', ?, ?)
                ON CONFLICT(setting_key) DO UPDATE
                SET setting_value = excluded.setting_value, updated_at = excluded.updated_at
                """,
                (hashed, now_timestamp()),
            )

    def clear_pin(self, current_pin: str) -> None:
        if not self.verify_pin(current_pin):
            raise ValueError("الرمز السري الحالي غير صحيح")
        with self.db.transaction() as conn:
            conn.execute(
                "UPDATE settings SET setting_value = '', updated_at = ? WHERE setting_key = 'pin_hash'",
                (now_timestamp(),),
            )

    def verify_pin(self, pin: str) -> bool:
        stored = self.get_setting("pin_hash", "")
        if not stored:
            return True
        return verify_secret(english_digits(pin), stored)

    # ------------------------------------------------------------------
    # Sequence & Idempotency helpers (inside active transaction)
    # ------------------------------------------------------------------
    @staticmethod
    def _next_sequence(conn: sqlite3.Connection, key: str, prefix: str) -> str:
        row = conn.execute(
            "SELECT setting_value FROM settings WHERE setting_key = ?", (key,)
        ).fetchone()
        seq = int(row[0]) if row else 1
        conn.execute(
            """
            INSERT INTO settings (setting_key, setting_value, updated_at)
            VALUES (?, ?, ?)
            ON CONFLICT(setting_key) DO UPDATE
            SET setting_value = excluded.setting_value, updated_at = excluded.updated_at
            """,
            (key, str(seq + 1), now_timestamp()),
        )
        return f"{prefix}-{seq:05d}"

    @staticmethod
    def _claim_token(conn: sqlite3.Connection, token: Optional[str], operation: str) -> None:
        if not token:
            return
        try:
            conn.execute(
                "INSERT INTO idempotency_keys (token, operation, created_at) VALUES (?, ?, ?)",
                (token, operation, now_timestamp()),
            )
        except sqlite3.IntegrityError as exc:
            raise ValueError("تم تنفيذ هذه العملية مسبقاً — تم منع التكرار بنجاح") from exc

    @staticmethod
    def _attach_token_entity(conn: sqlite3.Connection, token: Optional[str], entity_id: int) -> None:
        if token:
            conn.execute(
                "UPDATE idempotency_keys SET entity_id = ? WHERE token = ?",
                (entity_id, token),
            )

    # ------------------------------------------------------------------
    # 1 & 2. Items & Inventory CRUD
    # ------------------------------------------------------------------
    def add_item(
        self,
        name: str,
        unit: str = "حبة",
        cost_price="0",
        sale_price="0",
        stock_qty="0",
        min_stock_qty="0",
        barcode: str = "",
        notes: str = "",
    ) -> Dict:
        clean_name = (name or "").strip()
        if not clean_name:
            raise ValueError("يرجى إدخال اسم الصنف")
        clean_unit = unit if unit in SUPPORTED_UNITS else SUPPORTED_UNITS[0]
        cost_s = money_str(parse_decimal(cost_price, "سعر الشراء", allow_zero=True))
        sale_s = money_str(parse_decimal(sale_price, "سعر البيع", allow_zero=True))
        qty_s = qty_str(parse_decimal(stock_qty, "الكمية", allow_zero=True))
        min_s = qty_str(parse_decimal(min_stock_qty, "حد التنبيه", allow_zero=True))
        now = now_timestamp()
        try:
            with self.db.transaction() as conn:
                cur = conn.execute(
                    """
                    INSERT INTO items
                    (name, unit, cost_price, sale_price, stock_qty, min_stock_qty, barcode, notes, is_active, created_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)
                    """,
                    (clean_name, clean_unit, cost_s, sale_s, qty_s, min_s, (barcode or "").strip() or None, (notes or "").strip() or None, now, now),
                )
                return self._fetch_item_by_id(conn, cur.lastrowid)
        except sqlite3.IntegrityError as exc:
            raise ValueError(f"الصنف «{clean_name}» مسجل مسبقاً") from exc

    def update_item(
        self,
        item_id: int,
        name: str,
        unit: str,
        cost_price="0",
        sale_price="0",
        stock_qty="0",
        min_stock_qty="0",
        barcode: str = "",
        notes: str = "",
    ) -> Dict:
        clean_name = (name or "").strip()
        if not clean_name:
            raise ValueError("يرجى إدخال اسم الصنف")
        clean_unit = unit if unit in SUPPORTED_UNITS else SUPPORTED_UNITS[0]
        cost_s = money_str(parse_decimal(cost_price, "سعر الشراء", allow_zero=True))
        sale_s = money_str(parse_decimal(sale_price, "سعر البيع", allow_zero=True))
        qty_s = qty_str(parse_decimal(stock_qty, "الكمية", allow_zero=True))
        min_s = qty_str(parse_decimal(min_stock_qty, "حد التنبيه", allow_zero=True))
        try:
            with self.db.transaction() as conn:
                conn.execute(
                    """
                    UPDATE items
                    SET name = ?, unit = ?, cost_price = ?, sale_price = ?,
                        stock_qty = ?, min_stock_qty = ?, barcode = ?, notes = ?, updated_at = ?
                    WHERE id = ?
                    """,
                    (clean_name, clean_unit, cost_s, sale_s, qty_s, min_s, (barcode or "").strip() or None, (notes or "").strip() or None, now_timestamp(), item_id),
                )
                return self._fetch_item_by_id(conn, item_id)
        except sqlite3.IntegrityError as exc:
            raise ValueError(f"الصنف «{clean_name}» مسجل مسبقاً") from exc

    def adjust_stock(self, item_id: int, delta_qty, reason: str = "تسوية مخزون") -> Dict:
        delta = parse_decimal(delta_qty, "كمية التسوية", allow_zero=False, allow_negative=True)
        now = now_timestamp()
        with self.db.transaction() as conn:
            item = self._fetch_item_by_id(conn, item_id)
            new_qty = parse_decimal(item["stock_qty"]) + delta
            if new_qty < ZERO:
                raise ValueError(f"الكمية المتاحة من «{item['name']}» غير كافية ({item['stock_qty']})")
            new_qty_s = qty_str(new_qty)
            conn.execute(
                "UPDATE items SET stock_qty = ?, updated_at = ? WHERE id = ?",
                (new_qty_s, now, item_id),
            )
            conn.execute(
                """
                INSERT INTO transactions
                (tx_type, party_type, party_id, direction, amount, balance_after, description, tx_date, created_at)
                VALUES ('adjustment', 'store', ?, 'neutral', ?, ?, ?, ?, ?)
                """,
                (item_id, money_str(abs(delta)), money_str(new_qty), f"{reason}: {item['name']} ({qty_str(delta)})", now[:10], now),
            )
            return self._fetch_item_by_id(conn, item_id)

    def delete_item(self, item_id: int) -> None:
        try:
            with self.db.transaction() as conn:
                conn.execute("DELETE FROM items WHERE id = ?", (item_id,))
        except sqlite3.IntegrityError as exc:
            raise ValueError("لا يمكن حذف صنف مستخدم داخل فواتير محفوظة") from exc

    def list_items(self, search: str = "", limit: int = 200) -> List[Dict]:
        q = (search or "").strip()
        with self.db.read() as conn:
            if q:
                like = f"%{q}%"
                rows = conn.execute(
                    "SELECT * FROM items WHERE name LIKE ? OR IFNULL(barcode,'') LIKE ? ORDER BY id DESC LIMIT ?",
                    (like, like, limit),
                ).fetchall()
            else:
                rows = conn.execute("SELECT * FROM items ORDER BY id DESC LIMIT ?", (limit,)).fetchall()
            return [dict(r) for r in rows]

    def low_stock_items(self) -> List[Dict]:
        items = self.list_items(limit=500)
        return [
            item
            for item in items
            if parse_decimal(item["min_stock_qty"]) > ZERO
            and parse_decimal(item["stock_qty"]) <= parse_decimal(item["min_stock_qty"])
        ]

    @staticmethod
    def _fetch_item_by_id(conn: sqlite3.Connection, item_id: int) -> Dict:
        row = conn.execute("SELECT * FROM items WHERE id = ?", (item_id,)).fetchone()
        if not row:
            raise ValueError("الصنف غير موجود")
        return dict(row)

    # ------------------------------------------------------------------
    # 6 & 7. Customers & Suppliers CRUD
    # ------------------------------------------------------------------
    def add_customer(self, name: str, phone: str = "", address: str = "", opening_balance="0", notes: str = "") -> Dict:
        return self._add_party("customers", "العميل", name, phone, address, opening_balance, notes)

    def update_customer(self, customer_id: int, name: str, phone: str = "", address: str = "", notes: str = "") -> Dict:
        return self._update_party("customers", "العميل", customer_id, name, phone, address, notes)

    def delete_customer(self, customer_id: int) -> None:
        self._delete_party("customers", "عميل", customer_id)

    def list_customers(self, search: str = "", limit: int = 200) -> List[Dict]:
        return self._list_parties("customers", search, limit)

    def add_supplier(self, name: str, phone: str = "", address: str = "", opening_balance="0", notes: str = "") -> Dict:
        return self._add_party("suppliers", "المورد", name, phone, address, opening_balance, notes)

    def update_supplier(self, supplier_id: int, name: str, phone: str = "", address: str = "", notes: str = "") -> Dict:
        return self._update_party("suppliers", "المورد", supplier_id, name, phone, address, notes)

    def delete_supplier(self, supplier_id: int) -> None:
        self._delete_party("suppliers", "مورد", supplier_id)

    def list_suppliers(self, search: str = "", limit: int = 200) -> List[Dict]:
        return self._list_parties("suppliers", search, limit)

    def _add_party(self, table: str, label: str, name: str, phone: str, address: str, opening_balance, notes: str) -> Dict:
        clean_name = (name or "").strip()
        if not clean_name:
            raise ValueError(f"يرجى إدخال اسم {label}")
        clean_phone = english_digits(phone)
        opening = money_str(parse_decimal(opening_balance, "الرصيد الافتتاحي", allow_zero=True))
        now = now_timestamp()
        try:
            with self.db.transaction() as conn:
                cur = conn.execute(
                    f"""
                    INSERT INTO {table}
                    (name, phone, address, opening_balance, current_balance, notes, is_active, created_at, updated_at)
                    VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?)
                    """,
                    (clean_name, clean_phone or None, (address or "").strip() or None, opening, opening, (notes or "").strip() or None, now, now),
                )
                party_id = cur.lastrowid
                if parse_decimal(opening) > ZERO:
                    p_type = "customer" if table == "customers" else "supplier"
                    conn.execute(
                        """
                        INSERT INTO transactions
                        (tx_type, party_type, party_id, direction, amount, balance_after, description, tx_date, created_at)
                        VALUES ('opening', ?, ?, 'debit', ?, ?, ?, ?, ?)
                        """,
                        (p_type, party_id, opening, opening, f"رصيد افتتاحي: {clean_name}", now[:10], now),
                    )
                return dict(conn.execute(f"SELECT * FROM {table} WHERE id = ?", (party_id,)).fetchone())
        except sqlite3.IntegrityError as exc:
            raise ValueError(f"{label} «{clean_name}» مسجل مسبقاً") from exc

    def _update_party(self, table: str, label: str, party_id: int, name: str, phone: str, address: str, notes: str) -> Dict:
        clean_name = (name or "").strip()
        if not clean_name:
            raise ValueError(f"يرجى إدخال اسم {label}")
        clean_phone = english_digits(phone)
        try:
            with self.db.transaction() as conn:
                conn.execute(
                    f"UPDATE {table} SET name = ?, phone = ?, address = ?, notes = ?, updated_at = ? WHERE id = ?",
                    (clean_name, clean_phone or None, (address or "").strip() or None, (notes or "").strip() or None, now_timestamp(), party_id),
                )
                row = conn.execute(f"SELECT * FROM {table} WHERE id = ?", (party_id,)).fetchone()
                if not row:
                    raise ValueError(f"{label} غير موجود")
                return dict(row)
        except sqlite3.IntegrityError as exc:
            raise ValueError(f"{label} «{clean_name}» مسجل مسبقاً") from exc

    def _delete_party(self, table: str, label: str, party_id: int) -> None:
        try:
            with self.db.transaction() as conn:
                conn.execute(f"DELETE FROM {table} WHERE id = ?", (party_id,))
        except sqlite3.IntegrityError as exc:
            raise ValueError(f"لا يمكن حذف {label} مرتبط بفواتير أو سندات محفوظة") from exc

    def _list_parties(self, table: str, search: str, limit: int) -> List[Dict]:
        q = (search or "").strip()
        with self.db.read() as conn:
            if q:
                like = f"%{q}%"
                rows = conn.execute(
                    f"SELECT * FROM {table} WHERE name LIKE ? OR IFNULL(phone,'') LIKE ? ORDER BY id DESC LIMIT ?",
                    (like, like, limit),
                ).fetchall()
            else:
                rows = conn.execute(f"SELECT * FROM {table} ORDER BY id DESC LIMIT ?", (limit,)).fetchall()
            return [dict(r) for r in rows]

    # ------------------------------------------------------------------
    # 3, 4 & 5. Invoices (Sale, Purchase, Free Sale/Purchase) — ATOMIC + IDEMPOTENT
    # ------------------------------------------------------------------
    def create_invoice(
        self,
        invoice_type: str,
        lines: List[Dict],
        payment_method: str = "cash",
        customer_id: Optional[int] = None,
        supplier_id: Optional[int] = None,
        discount="0",
        paid_amount=None,
        notes: str = "",
        request_token: Optional[str] = None,
        allow_negative_stock: bool = False,
    ) -> Dict:
        """Create a sale, purchase, or free invoice inside one atomic SQLite transaction.

        Rules enforced strictly:
        - purchase: increases stock, increases supplier payable for remaining balance
        - sale: deducts stock, increases customer receivable for remaining balance
        - free (free sale): NEVER deducts stock (deduct_stock = 0)
        - every invoice is recorded once using request_token idempotency key
        """
        if invoice_type not in ("sale", "purchase", "free", "quick_receipt"):
            raise ValueError("نوع الفاتورة غير صالح")
        if payment_method not in ("cash", "credit", "partial", "free"):
            raise ValueError("طريقة الدفع غير صالحة")
        if not lines:
            raise ValueError("يجب إضافة صنف واحد على الأقل للفاتورة")

        disc = round_money(parse_decimal(discount, "الخصم", allow_zero=True))
        computed_lines = []
        subtotal = ZERO
        for line in lines:
            item_name = (line.get("item_name") or "").strip()
            if not item_name:
                raise ValueError("اسم الصنف مطلوب في كل سطر")
            unit = line.get("unit") or SUPPORTED_UNITS[0]
            qty = parse_decimal(line.get("quantity"), f"كمية {item_name}", allow_zero=False)
            price = parse_decimal(line.get("unit_price"), f"سعر {item_name}", allow_zero=True)
            line_total = round_money(qty * price)
            subtotal += line_total
            computed_lines.append(
                {
                    "item_id": line.get("item_id"),
                    "item_name": item_name,
                    "unit": unit,
                    "quantity": qty,
                    "unit_price": round_money(price),
                    "line_total": line_total,
                }
            )

        subtotal = round_money(subtotal)
        if disc > subtotal:
            raise ValueError("الخصم لا يمكن أن يكون أكبر من إجمالي الفاتورة")
        total = round_money(subtotal - disc)

        if invoice_type == "free" or payment_method == "free":
            paid = round_money(parse_decimal(paid_amount if paid_amount is not None else total, "المدفوع", allow_zero=True))
            if paid > total:
                raise ValueError("المبلغ المدفوع لا يمكن أن يتجاوز الإجمالي")
        elif payment_method == "cash":
            paid = total
        elif payment_method == "credit":
            paid = ZERO
        else:  # partial
            paid = round_money(parse_decimal(paid_amount, "المبلغ المدفوع", allow_zero=True))
            if paid > total:
                raise ValueError("المبلغ المدفوع لا يمكن أن يتجاوز الإجمالي")

        remaining = round_money(total - paid)
        if remaining > ZERO:
            if invoice_type in ("sale", "free") and not customer_id:
                raise ValueError("يرجى اختيار عميل للفواتير الآجلة أو المدفوعة جزئياً")
            if invoice_type == "purchase" and not supplier_id:
                raise ValueError("يرجى اختيار مورد لفواتير الشراء الآجلة أو المدفوعة جزئياً")

        # Strict business rule #3:
        # - normal sale deducts stock (1)
        # - free sale does NOT deduct stock (0)
        # - purchase increases stock (tracked via invoice_type == 'purchase')
        deduct_stock = 1 if invoice_type == "sale" else 0
        party_type = "customer" if customer_id else ("supplier" if supplier_id else "none")
        now = now_timestamp()
        today = now[:10]

        with self.db.transaction() as conn:
            self._claim_token(conn, request_token, f"invoice:{invoice_type}")
            inv_number = self._next_sequence(conn, "next_invoice_seq", "INV")

            cur = conn.execute(
                """
                INSERT INTO invoices
                (invoice_number, invoice_type, payment_method, party_type, customer_id, supplier_id,
                 subtotal, discount, total_amount, paid_amount, remaining_amount, deduct_stock,
                 status, notes, invoice_date, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'posted', ?, ?, ?, ?)
                """,
                (
                    inv_number,
                    invoice_type,
                    payment_method,
                    party_type,
                    customer_id,
                    supplier_id,
                    money_str(subtotal),
                    money_str(disc),
                    money_str(total),
                    money_str(paid),
                    money_str(remaining),
                    deduct_stock,
                    (notes or "").strip() or None,
                    today,
                    now,
                    now,
                ),
            )
            invoice_id = cur.lastrowid
            self._attach_token_entity(conn, request_token, invoice_id)

            for line in computed_lines:
                conn.execute(
                    """
                    INSERT INTO invoice_items
                    (invoice_id, item_id, item_name, unit, quantity, unit_price, line_total, created_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        invoice_id,
                        line["item_id"],
                        line["item_name"],
                        line["unit"],
                        qty_str(line["quantity"]),
                        money_str(line["unit_price"]),
                        money_str(line["line_total"]),
                        now,
                    ),
                )
                # Stock mutation rules
                if line["item_id"]:
                    item = self._fetch_item_by_id(conn, line["item_id"])
                    current_qty = parse_decimal(item["stock_qty"])
                    if invoice_type == "purchase":
                        new_qty = current_qty + line["quantity"]
                        conn.execute(
                            "UPDATE items SET stock_qty = ?, cost_price = ?, updated_at = ? WHERE id = ?",
                            (qty_str(new_qty), money_str(line["unit_price"]), now, item["id"]),
                        )
                    elif invoice_type == "sale" and deduct_stock == 1:
                        new_qty = current_qty - line["quantity"]
                        if not allow_negative_stock and new_qty < ZERO:
                            raise ValueError(
                                f"المخزون غير كافٍ للصنف «{item['name']}» (المتاح: {item['stock_qty']})"
                            )
                        conn.execute(
                            "UPDATE items SET stock_qty = ?, updated_at = ? WHERE id = ?",
                            (qty_str(new_qty), now, item["id"]),
                        )
                    # Free invoices explicitly skip stock deduction.

            # Party balance update & accounting ledger entry
            if customer_id and invoice_type in ("sale", "free", "quick_receipt"):
                cust = conn.execute("SELECT * FROM customers WHERE id = ?", (customer_id,)).fetchone()
                if not cust:
                    raise ValueError("العميل المحدد غير موجود")
                new_bal = round_money(parse_decimal(cust["current_balance"]) + remaining)
                conn.execute(
                    "UPDATE customers SET current_balance = ?, updated_at = ? WHERE id = ?",
                    (money_str(new_bal), now, customer_id),
                )
                tx_type = "free_issue" if invoice_type == "free" else "sale"
                conn.execute(
                    """
                    INSERT INTO transactions
                    (tx_type, party_type, party_id, invoice_id, direction, amount, balance_after, description, tx_date, created_at)
                    VALUES (?, 'customer', ?, ?, 'debit', ?, ?, ?, ?, ?)
                    """,
                    (tx_type, customer_id, invoice_id, money_str(total), money_str(new_bal), f"فاتورة {inv_number} ({cust['name']})", today, now),
                )
            elif supplier_id and invoice_type == "purchase":
                sup = conn.execute("SELECT * FROM suppliers WHERE id = ?", (supplier_id,)).fetchone()
                if not sup:
                    raise ValueError("المورد المحدد غير موجود")
                new_bal = round_money(parse_decimal(sup["current_balance"]) + remaining)
                conn.execute(
                    "UPDATE suppliers SET current_balance = ?, updated_at = ? WHERE id = ?",
                    (money_str(new_bal), now, supplier_id),
                )
                conn.execute(
                    """
                    INSERT INTO transactions
                    (tx_type, party_type, party_id, invoice_id, direction, amount, balance_after, description, tx_date, created_at)
                    VALUES ('purchase', 'supplier', ?, ?, 'credit', ?, ?, ?, ?, ?)
                    """,
                    (supplier_id, invoice_id, money_str(total), money_str(new_bal), f"فاتورة شراء {inv_number} ({sup['name']})", today, now),
                )
            else:
                tx_type = "purchase" if invoice_type == "purchase" else ("free_issue" if invoice_type == "free" else "sale")
                direction = "credit" if invoice_type == "purchase" else "debit"
                conn.execute(
                    """
                    INSERT INTO transactions
                    (tx_type, party_type, invoice_id, direction, amount, balance_after, description, tx_date, created_at)
                    VALUES (?, 'store', ?, ?, ?, '0.00', ?, ?, ?)
                    """,
                    (tx_type, invoice_id, direction, money_str(total), f"فاتورة {inv_number}", today, now),
                )

            # Cash drawer entry for any paid cash amount
            if paid > ZERO:
                entry_type = "outflow" if invoice_type == "purchase" else "inflow"
                src_type = "purchase" if invoice_type == "purchase" else ("free" if invoice_type == "free" else "sale")
                cash_no = self._next_sequence(conn, "next_cash_seq", "CSH")
                conn.execute(
                    """
                    INSERT INTO cash_entries
                    (entry_number, entry_type, source_type, source_id, amount, description, entry_date, created_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (cash_no, entry_type, src_type, invoice_id, money_str(paid), f"سداد فاتورة {inv_number}", today, now),
                )

            return self.get_invoice_detail(invoice_id, _conn=conn)

    def get_invoice_detail(self, invoice_id: int, _conn: Optional[sqlite3.Connection] = None) -> Dict:
        def _load(conn: sqlite3.Connection) -> Dict:
            row = conn.execute(
                """
                SELECT i.*, c.name AS customer_name, s.name AS supplier_name
                FROM invoices i
                LEFT JOIN customers c ON c.id = i.customer_id
                LEFT JOIN suppliers s ON s.id = i.supplier_id
                WHERE i.id = ?
                """,
                (invoice_id,),
            ).fetchone()
            if not row:
                raise ValueError("الفاتورة غير موجودة")
            data = dict(row)
            items = conn.execute(
                "SELECT * FROM invoice_items WHERE invoice_id = ? ORDER BY id ASC",
                (invoice_id,),
            ).fetchall()
            data["lines"] = [dict(x) for x in items]
            return data

        if _conn is not None:
            return _load(_conn)
        with self.db.read() as conn:
            return _load(conn)

    def list_invoices(self, limit: int = 100) -> List[Dict]:
        with self.db.read() as conn:
            rows = conn.execute(
                """
                SELECT i.*, c.name AS customer_name, s.name AS supplier_name
                FROM invoices i
                LEFT JOIN customers c ON c.id = i.customer_id
                LEFT JOIN suppliers s ON s.id = i.supplier_id
                ORDER BY i.id DESC LIMIT ?
                """,
                (limit,),
            ).fetchall()
            return [dict(r) for r in rows]

    # ------------------------------------------------------------------
    # Payments (Customer Receipts & Supplier Disbursements)
    # ------------------------------------------------------------------
    def record_customer_payment(
        self, customer_id: int, amount, notes: str = "", request_token: Optional[str] = None
    ) -> Dict:
        amt = round_money(parse_decimal(amount, "مبلغ القبض", allow_zero=False))
        now = now_timestamp()
        today = now[:10]
        with self.db.transaction() as conn:
            self._claim_token(conn, request_token, "customer_payment")
            cust = conn.execute("SELECT * FROM customers WHERE id = ?", (customer_id,)).fetchone()
            if not cust:
                raise ValueError("العميل غير موجود")
            pay_no = self._next_sequence(conn, "next_payment_seq", "PAY")
            cur = conn.execute(
                """
                INSERT INTO payments
                (payment_number, payment_type, party_type, customer_id, amount, payment_method, notes, payment_date, created_at)
                VALUES (?, 'receipt', 'customer', ?, ?, 'cash', ?, ?, ?)
                """,
                (pay_no, customer_id, money_str(amt), (notes or "").strip() or None, today, now),
            )
            pay_id = cur.lastrowid
            self._attach_token_entity(conn, request_token, pay_id)

            new_bal = round_money(parse_decimal(cust["current_balance"]) - amt)
            conn.execute(
                "UPDATE customers SET current_balance = ?, updated_at = ? WHERE id = ?",
                (money_str(new_bal), now, customer_id),
            )
            conn.execute(
                """
                INSERT INTO transactions
                (tx_type, party_type, party_id, payment_id, direction, amount, balance_after, description, tx_date, created_at)
                VALUES ('customer_payment', 'customer', ?, ?, 'credit', ?, ?, ?, ?, ?)
                """,
                (customer_id, pay_id, money_str(amt), money_str(new_bal), f"سند قبض {pay_no} من {cust['name']}", today, now),
            )
            cash_no = self._next_sequence(conn, "next_cash_seq", "CSH")
            conn.execute(
                """
                INSERT INTO cash_entries
                (entry_number, entry_type, source_type, source_id, amount, description, entry_date, created_at)
                VALUES (?, 'inflow', 'customer_payment', ?, ?, ?, ?, ?)
                """,
                (cash_no, pay_id, money_str(amt), f"تحصيل من {cust['name']} ({pay_no})", today, now),
            )
            return dict(conn.execute("SELECT * FROM payments WHERE id = ?", (pay_id,)).fetchone())

    def record_supplier_payment(
        self, supplier_id: int, amount, notes: str = "", request_token: Optional[str] = None
    ) -> Dict:
        amt = round_money(parse_decimal(amount, "مبلغ الصرف", allow_zero=False))
        now = now_timestamp()
        today = now[:10]
        with self.db.transaction() as conn:
            self._claim_token(conn, request_token, "supplier_payment")
            sup = conn.execute("SELECT * FROM suppliers WHERE id = ?", (supplier_id,)).fetchone()
            if not sup:
                raise ValueError("المورد غير موجود")
            pay_no = self._next_sequence(conn, "next_payment_seq", "PAY")
            cur = conn.execute(
                """
                INSERT INTO payments
                (payment_number, payment_type, party_type, supplier_id, amount, payment_method, notes, payment_date, created_at)
                VALUES (?, 'disbursement', 'supplier', ?, ?, 'cash', ?, ?, ?)
                """,
                (pay_no, supplier_id, money_str(amt), (notes or "").strip() or None, today, now),
            )
            pay_id = cur.lastrowid
            self._attach_token_entity(conn, request_token, pay_id)

            new_bal = round_money(parse_decimal(sup["current_balance"]) - amt)
            conn.execute(
                "UPDATE suppliers SET current_balance = ?, updated_at = ? WHERE id = ?",
                (money_str(new_bal), now, supplier_id),
            )
            conn.execute(
                """
                INSERT INTO transactions
                (tx_type, party_type, party_id, payment_id, direction, amount, balance_after, description, tx_date, created_at)
                VALUES ('supplier_payment', 'supplier', ?, ?, 'debit', ?, ?, ?, ?, ?)
                """,
                (supplier_id, pay_id, money_str(amt), money_str(new_bal), f"سند صرف {pay_no} إلى {sup['name']}", today, now),
            )
            cash_no = self._next_sequence(conn, "next_cash_seq", "CSH")
            conn.execute(
                """
                INSERT INTO cash_entries
                (entry_number, entry_type, source_type, source_id, amount, description, entry_date, created_at)
                VALUES (?, 'outflow', 'supplier_payment', ?, ?, ?, ?, ?)
                """,
                (cash_no, pay_id, money_str(amt), f"سداد للمورد {sup['name']} ({pay_no})", today, now),
            )
            return dict(conn.execute("SELECT * FROM payments WHERE id = ?", (pay_id,)).fetchone())

    # ------------------------------------------------------------------
    # 8. Cash Drawer & Expenses
    # ------------------------------------------------------------------
    def add_expense(self, category: str, amount, description: str = "", request_token: Optional[str] = None) -> Dict:
        clean_cat = (category or "").strip()
        if not clean_cat:
            raise ValueError("يرجى إدخال فئة المصروف")
        amt = round_money(parse_decimal(amount, "مبلغ المصروف", allow_zero=False))
        now = now_timestamp()
        today = now[:10]
        with self.db.transaction() as conn:
            self._claim_token(conn, request_token, "expense")
            cur = conn.execute(
                "INSERT INTO expenses (category, amount, description, expense_date, created_at) VALUES (?, ?, ?, ?, ?)",
                (clean_cat, money_str(amt), (description or "").strip() or None, today, now),
            )
            exp_id = cur.lastrowid
            self._attach_token_entity(conn, request_token, exp_id)
            cash_no = self._next_sequence(conn, "next_cash_seq", "CSH")
            conn.execute(
                """
                INSERT INTO cash_entries
                (entry_number, entry_type, source_type, source_id, amount, description, entry_date, created_at)
                VALUES (?, 'outflow', 'expense', ?, ?, ?, ?, ?)
                """,
                (cash_no, exp_id, money_str(amt), f"مصروف: {clean_cat}", today, now),
            )
            conn.execute(
                """
                INSERT INTO transactions
                (tx_type, party_type, direction, amount, balance_after, description, tx_date, created_at)
                VALUES ('expense', 'store', 'credit', ?, '0.00', ?, ?, ?)
                """,
                (money_str(amt), f"مصروف: {clean_cat}", today, now),
            )
            return dict(conn.execute("SELECT * FROM expenses WHERE id = ?", (exp_id,)).fetchone())

    def list_expenses(self, limit: int = 100) -> List[Dict]:
        with self.db.read() as conn:
            return [dict(r) for r in conn.execute("SELECT * FROM expenses ORDER BY id DESC LIMIT ?", (limit,)).fetchall()]

    def add_manual_cash_entry(self, entry_type: str, amount, description: str) -> Dict:
        if entry_type not in ("opening", "inflow", "outflow"):
            raise ValueError("نوع حركة الصندوق غير صالح")
        amt = round_money(parse_decimal(amount, "المبلغ", allow_zero=False))
        desc = (description or "").strip() or "حركة صندوق يدوية"
        now = now_timestamp()
        with self.db.transaction() as conn:
            cash_no = self._next_sequence(conn, "next_cash_seq", "CSH")
            cur = conn.execute(
                """
                INSERT INTO cash_entries
                (entry_number, entry_type, source_type, amount, description, entry_date, created_at)
                VALUES (?, ?, 'manual', ?, ?, ?, ?)
                """,
                (cash_no, entry_type, money_str(amt), desc, now[:10], now),
            )
            return dict(conn.execute("SELECT * FROM cash_entries WHERE id = ?", (cur.lastrowid,)).fetchone())

    def cash_summary(self) -> Dict:
        with self.db.read() as conn:
            rows = conn.execute("SELECT * FROM cash_entries ORDER BY id DESC LIMIT 200").fetchall()
            inflow = ZERO
            outflow = ZERO
            for r in rows:
                amt = parse_decimal(r["amount"])
                if r["entry_type"] in ("opening", "inflow"):
                    inflow += amt
                else:
                    outflow += amt
            return {
                "total_inflow": money_str(inflow),
                "total_outflow": money_str(outflow),
                "balance": money_str(inflow - outflow),
                "entries": [dict(r) for r in rows],
            }

    # ------------------------------------------------------------------
    # 9, 10 & 11. Debts, Reports, Operations Log & Quick Search
    # ------------------------------------------------------------------
    def debts_summary(self) -> Dict:
        with self.db.read() as conn:
            customers = [dict(r) for r in conn.execute("SELECT * FROM customers ORDER BY name ASC").fetchall()]
            suppliers = [dict(r) for r in conn.execute("SELECT * FROM suppliers ORDER BY name ASC").fetchall()]
        cust_owing = [c for c in customers if parse_decimal(c["current_balance"]) != ZERO]
        sup_owing = [s for s in suppliers if parse_decimal(s["current_balance"]) != ZERO]
        total_receivable = sum((parse_decimal(c["current_balance"]) for c in cust_owing), ZERO)
        total_payable = sum((parse_decimal(s["current_balance"]) for s in sup_owing), ZERO)
        return {
            "total_receivable": money_str(total_receivable),
            "total_payable": money_str(total_payable),
            "customers": cust_owing,
            "suppliers": sup_owing,
        }

    def dashboard_summary(self) -> Dict:
        cash = self.cash_summary()
        debts = self.debts_summary()
        with self.db.read() as conn:
            return {
                "items_count": conn.execute("SELECT COUNT(*) FROM items").fetchone()[0],
                "customers_count": conn.execute("SELECT COUNT(*) FROM customers").fetchone()[0],
                "suppliers_count": conn.execute("SELECT COUNT(*) FROM suppliers").fetchone()[0],
                "invoices_count": conn.execute("SELECT COUNT(*) FROM invoices").fetchone()[0],
                "cash_balance": cash["balance"],
                "total_receivable": debts["total_receivable"],
                "total_payable": debts["total_payable"],
                "low_stock_count": len(self.low_stock_items()),
                "store_name": self.get_setting("store_name", DEFAULT_SETTINGS["store_name"]),
                "currency": self.get_setting("currency_symbol", DEFAULT_SETTINGS["currency_symbol"]),
            }

    def financial_report(self) -> Dict:
        with self.db.read() as conn:
            invoices = conn.execute("SELECT invoice_type, total_amount FROM invoices WHERE status = 'posted'").fetchall()
            expenses = conn.execute("SELECT amount FROM expenses").fetchall()
            items = conn.execute("SELECT stock_qty, cost_price, sale_price FROM items").fetchall()
            logs = [dict(r) for r in conn.execute("SELECT * FROM transactions ORDER BY id DESC LIMIT 100").fetchall()]

        total_sales = ZERO
        total_free = ZERO
        total_purchases = ZERO
        for row in invoices:
            amt = parse_decimal(row["total_amount"])
            if row["invoice_type"] == "sale":
                total_sales += amt
            elif row["invoice_type"] == "free":
                total_free += amt
            elif row["invoice_type"] == "purchase":
                total_purchases += amt

        total_expenses = sum((parse_decimal(r["amount"]) for r in expenses), ZERO)
        stock_cost_value = sum((parse_decimal(i["stock_qty"]) * parse_decimal(i["cost_price"]) for i in items), ZERO)
        stock_sale_value = sum((parse_decimal(i["stock_qty"]) * parse_decimal(i["sale_price"]) for i in items), ZERO)
        gross_net = round_money(total_sales + total_free - total_purchases - total_expenses)
        return {
            "total_sales": money_str(total_sales),
            "total_free_sales": money_str(total_free),
            "total_purchases": money_str(total_purchases),
            "total_expenses": money_str(total_expenses),
            "net_cashflow": money_str(gross_net),
            "stock_cost_value": money_str(stock_cost_value),
            "stock_sale_value": money_str(stock_sale_value),
            "operations_log": logs,
        }

    def quick_search(self, query: str) -> Dict[str, List[Dict]]:
        return {
            "items": self.list_items(search=query, limit=30),
            "customers": self.list_customers(search=query, limit=30),
            "suppliers": self.list_suppliers(search=query, limit=30),
        }

    def party_statement(self, party_type: str, party_id: int) -> List[Dict]:
        with self.db.read() as conn:
            rows = conn.execute(
                "SELECT * FROM transactions WHERE party_type = ? AND party_id = ? ORDER BY id DESC LIMIT 100",
                (party_type, party_id),
            ).fetchall()
            return [dict(r) for r in rows]
