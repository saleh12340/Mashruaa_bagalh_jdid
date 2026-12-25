"""Core operational Kivy screens: Home, Items, Invoices, Customers, Suppliers."""

from typing import Dict, List, Optional

from kivy.app import App
from kivy.metrics import dp
from kivy.uix.boxlayout import BoxLayout
from kivy.uix.gridlayout import GridLayout
from kivy.uix.popup import Popup
from kivy.uix.screenmanager import Screen
from kivy.uix.scrollview import ScrollView

from kivy_app.core.arabic_text import ar
from kivy_app.core.money import format_money, money_str, parse_decimal, qty_str
from kivy_app.data.schema import SUPPORTED_UNITS
from kivy_app.services.export_print import (
    INVOICE_TYPE_LABELS,
    format_invoice_text,
    generate_invoice_pdf,
    print_invoice_bluetooth,
    share_invoice_via_whatsapp,
)
from kivy_app.ui.helpers import (
    C_AMBER,
    C_BG,
    C_DARK,
    C_GREEN,
    C_MUTED,
    C_PRIMARY,
    C_RED,
    C_SLATE,
    C_TEXT,
    C_WHITE,
    FONT_NAME,
    make_button,
    make_header,
    make_input,
    make_label,
    make_scrollable_list,
    make_spinner,
    run_async,
    show_confirm,
    show_message,
    spinner_value,
)


class BaseGroceryScreen(Screen):
    def repo(self):
        return App.get_running_app().repo

    def db(self):
        return App.get_running_app().db

    def go(self, screen_name: str):
        self.manager.current = screen_name

    def font_path(self) -> str:
        return App.get_running_app().font_path

    def export_dir(self) -> str:
        return App.get_running_app().export_dir


class HomeScreen(BaseGroceryScreen):
    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        root = BoxLayout(orientation="vertical", padding=dp(8), spacing=dp(6))

        self.title_lbl = make_label("بقالة العزي للمواد الغذائية", size_sp=18, color=C_DARK, bold=True, height_dp=34)
        self.kpi_lbl = make_label("جاري التحميل...", size_sp=12.5, color=C_MUTED, height_dp=40)
        root.add_widget(self.title_lbl)
        root.add_widget(self.kpi_lbl)

        # Quick unified search bar
        search_row = BoxLayout(orientation="horizontal", size_hint_y=None, height=dp(42), spacing=dp(6))
        self.search_btn = make_button("بحث", bg=C_PRIMARY, height_dp=40, size_sp=13, on_press=lambda _b: self._do_search())
        self.search_btn.size_hint_x = None
        self.search_btn.width = dp(68)
        self.search_input = make_input("بحث سريع: صنف / عميل / مورد", height_dp=40)
        search_row.add_widget(self.search_btn)
        search_row.add_widget(self.search_input)
        root.add_widget(search_row)

        # Compact 2-column navigation grid (zero huge cards)
        grid = GridLayout(cols=2, spacing=dp(6), padding=(0, dp(4)))
        nav_items = [
            ("الفواتير (بيع/شراء/حر)", C_PRIMARY, "invoices"),
            ("الأصناف والمخزون", C_GREEN, "items"),
            ("العملاء", C_DARK, "customers"),
            ("الموردون", C_AMBER, "suppliers"),
            ("الصندوق والمصروفات", C_PRIMARY, "cash"),
            ("الديون والمستحقات", C_RED, "debts"),
            ("التقارير وسجل العمليات", C_DARK, "reports"),
            ("النسخ الاحتياطي", C_GREEN, "backup"),
            ("الإعدادات والطابعة", C_SLATE, "settings"),
        ]
        for label, bg, target in nav_items:
            fg = C_DARK if bg == C_SLATE else C_WHITE
            btn = make_button(label, bg=bg, fg=fg, height_dp=50, size_sp=13.5, on_press=lambda _b, t=target: self.go(t))
            grid.add_widget(btn)
        root.add_widget(grid)
        self.add_widget(root)

    def on_pre_enter(self, *_args):
        self.refresh_summary()

    def refresh_summary(self):
        def _load():
            return self.repo().dashboard_summary()

        def _ok(s: Dict):
            cur = s["currency"]
            self.title_lbl.text = ar(s["store_name"])
            self.kpi_lbl.text = ar(
                f"الصندوق: {format_money(s['cash_balance'], cur)} | "
                f"لنا: {format_money(s['total_receivable'], cur)} | "
                f"علينا: {format_money(s['total_payable'], cur)}\n"
                f"الأصناف: {s['items_count']} | الفواتير: {s['invoices_count']} | نقص مخزون: {s['low_stock_count']}"
            )

        run_async(_load, on_ok=lambda s: _ok(s), on_err=lambda e: show_message("خطأ", str(e), True))

    def _do_search(self):
        q = self.search_input.text.strip()
        if not q:
            show_message("بحث", "يرجى كتابة كلمة بحث")
            return
        run_async(
            lambda: self.repo().quick_search(q),
            on_ok=lambda res: self._show_search_results(q, res),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )

    def _show_search_results(self, q: str, res: Dict):
        lines = []
        if res["items"]:
            lines.append("— الأصناف —")
            for i in res["items"]:
                lines.append(f"{i['name']} ({i['stock_qty']} {i['unit']}) - {i['sale_price']}")
        if res["customers"]:
            lines.append("— العملاء —")
            for c in res["customers"]:
                lines.append(f"{c['name']} | رصيد: {c['current_balance']}")
        if res["suppliers"]:
            lines.append("— الموردون —")
            for s in res["suppliers"]:
                lines.append(f"{s['name']} | رصيد: {s['current_balance']}")
        show_message(f"نتائج البحث: {q}", "\n".join(lines) if lines else "لا توجد نتائج مطابقة")


class ItemsScreen(BaseGroceryScreen):
    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        root = BoxLayout(orientation="vertical", padding=dp(6), spacing=dp(4))
        root.add_widget(make_header("الأصناف والمخزون", on_back=lambda _b: self.go("home"), action_text="+ صنف", on_action=lambda _b: self._open_item_form(None)))

        s_row = BoxLayout(size_hint_y=None, height=dp(42), spacing=dp(6))
        self.search_input = make_input("بحث باسم الصنف أو الباركود", height_dp=40)
        btn = make_button("بحث", height_dp=40, size_sp=13, on_press=lambda _b: self.reload())
        btn.size_hint_x = None
        btn.width = dp(64)
        s_row.add_widget(btn)
        s_row.add_widget(self.search_input)
        root.add_widget(s_row)

        scroll, self.list_box = make_scrollable_list()
        root.add_widget(scroll)
        self.add_widget(root)

    def on_pre_enter(self, *_args):
        self.reload()

    def reload(self):
        q = self.search_input.text.strip()
        run_async(
            lambda: (self.repo().list_items(search=q), self.repo().get_setting("currency_symbol", "ر.ي")),
            on_ok=lambda data: self._render(data[0], data[1]),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )

    def _render(self, items: List[Dict], cur: str):
        self.list_box.clear_widgets()
        if not items:
            self.list_box.add_widget(make_label("لا توجد أصناف مسجلة بعد", color=C_MUTED, halign="center", height_dp=60))
            return
        for item in items:
            low = parse_decimal(item["min_stock_qty"]) > 0 and parse_decimal(item["stock_qty"]) <= parse_decimal(item["min_stock_qty"])
            title = f"{item['name']} ({item['unit']}) | مخزون: {item['stock_qty']}" + (" [منخفض]" if low else "")
            bg = C_RED if low else C_SLATE
            fg = C_WHITE if low else C_TEXT
            btn = make_button(
                f"{title}\nشراء: {item['cost_price']} | بيع: {format_money(item['sale_price'], cur)}",
                bg=bg,
                fg=fg,
                height_dp=54,
                size_sp=12.5,
                on_press=lambda _b, rec=item: self._open_item_form(rec),
            )
            self.list_box.add_widget(btn)

    def _open_item_form(self, existing: Optional[Dict]):
        box = BoxLayout(orientation="vertical", padding=dp(10), spacing=dp(6))
        et_name = make_input("اسم الصنف", existing["name"] if existing else "")
        sp_unit = make_spinner(list(SUPPORTED_UNITS), existing["unit"] if existing else "حبة")
        et_cost = make_input("سعر الشراء", existing["cost_price"] if existing else "0")
        et_sale = make_input("سعر البيع", existing["sale_price"] if existing else "0")
        et_qty = make_input("الكمية الحالية", existing["stock_qty"] if existing else "0")
        et_min = make_input("حد التنبيه", existing["min_stock_qty"] if existing else "0")
        for w in (et_name, sp_unit, et_cost, et_sale, et_qty, et_min):
            box.add_widget(w)

        popup = Popup(
            title=ar("تعديل صنف" if existing else "إضافة صنف جديد"),
            title_font=FONT_NAME,
            content=box,
            size_hint=(0.94, None),
            height=dp(390),
        )
        btns = BoxLayout(size_hint_y=None, height=dp(44), spacing=dp(6))
        if existing:
            btns.add_widget(
                make_button(
                    "حذف",
                    bg=C_RED,
                    on_press=lambda _b: (
                        popup.dismiss(),
                        show_confirm(
                            "حذف الصنف",
                            f"حذف «{existing['name']}»؟",
                            lambda: run_async(
                                lambda: self.repo().delete_item(existing["id"]),
                                on_ok=lambda _r: self.reload(),
                                on_err=lambda e: show_message("تعذر الحذف", str(e), True),
                            ),
                        ),
                    ),
                )
            )
        btns.add_widget(make_button("إلغاء", bg=C_SLATE, fg=C_DARK, on_press=lambda _b: popup.dismiss()))

        def _save(_b):
            vals = (
                et_name.text,
                spinner_value(sp_unit),
                et_cost.text,
                et_sale.text,
                et_qty.text,
                et_min.text,
            )

            def _op():
                if existing:
                    return self.repo().update_item(existing["id"], *vals)
                return self.repo().add_item(*vals)

            run_async(
                _op,
                on_ok=lambda _r: (popup.dismiss(), self.reload()),
                on_err=lambda e: show_message("خطأ في الإدخال", str(e), True),
            )

        btns.add_widget(make_button("حفظ", bg=C_GREEN, on_press=_save))
        box.add_widget(btns)
        popup.open()


class InvoicesScreen(BaseGroceryScreen):
    """Full invoice creator (sale / purchase / free) with idempotency token & PDF/WhatsApp/BT print."""

    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        self.draft_lines: List[Dict] = []
        self.draft_token: str = ""
        self._saving = False

        root = BoxLayout(orientation="vertical", padding=dp(6), spacing=dp(4))
        root.add_widget(make_header("الفواتير", on_back=lambda _b: self.go("home"), action_text="+ جديدة", on_action=lambda _b: self._open_new_invoice()))
        scroll, self.list_box = make_scrollable_list()
        root.add_widget(scroll)
        self.add_widget(root)

    def on_pre_enter(self, *_args):
        self.reload()

    def reload(self):
        run_async(
            lambda: (self.repo().list_invoices(limit=80), self.repo().get_setting("currency_symbol", "ر.ي")),
            on_ok=lambda data: self._render(data[0], data[1]),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )

    def _render(self, invoices: List[Dict], cur: str):
        self.list_box.clear_widgets()
        if not invoices:
            self.list_box.add_widget(make_label("لا توجد فواتير بعد. اضغط «+ جديدة»", color=C_MUTED, halign="center", height_dp=60))
            return
        for inv in invoices:
            t_label = INVOICE_TYPE_LABELS.get(inv["invoice_type"], inv["invoice_type"])
            party = inv.get("customer_name") or inv.get("supplier_name") or "نقدي"
            txt = f"{inv['invoice_number']} | {t_label} | {party}\nالإجمالي: {format_money(inv['total_amount'], cur)} | متبقي: {format_money(inv['remaining_amount'], cur)}"
            color = C_GREEN if inv["invoice_type"] == "sale" else (C_AMBER if inv["invoice_type"] == "purchase" else C_PRIMARY)
            self.list_box.add_widget(
                make_button(txt, bg=color, height_dp=54, size_sp=12, on_press=lambda _b, iid=inv["id"]: self._open_invoice_detail(iid))
            )

    def _open_new_invoice(self):
        self.draft_lines = []
        self.draft_token = self.repo().new_request_token()
        self._saving = False

        run_async(
            lambda: (self.repo().list_items(limit=300), self.repo().list_customers(limit=300), self.repo().list_suppliers(limit=300)),
            on_ok=lambda data: self._build_invoice_popup(*data),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )

    def _build_invoice_popup(self, items: List[Dict], customers: List[Dict], suppliers: List[Dict]):
        scroll = ScrollView(do_scroll_x=False)
        box = BoxLayout(orientation="vertical", padding=dp(8), spacing=dp(5), size_hint_y=None)
        box.bind(minimum_height=box.setter("height"))
        scroll.add_widget(box)

        sp_type = make_spinner(["فاتورة بيع (تخصم المخزون)", "فاتورة شراء (تزيد المخزون)", "فاتورة بيع حرة (لا تخصم المخزون)"])
        sp_pay = make_spinner(["نقداً", "آجل", "دفع جزئي"])
        party_names = ["بدون طرف (نقدي)"] + [f"عميل#{c['id']}: {c['name']}" for c in customers] + [f"مورد#{s['id']}: {s['name']}" for s in suppliers]
        sp_party = make_spinner(party_names)

        item_choices = [f"#{i['id']}: {i['name']} ({i['sale_price']})" for i in items]
        sp_item = make_spinner(item_choices if item_choices else ["أدخل صنفاً حراً"])
        et_free_name = make_input("أو اسم صنف حر (للفاتورة الحرة)")
        et_qty = make_input("الكمية", "1")
        et_price = make_input("سعر الوحدة", "")
        et_discount = make_input("الخصم", "0")
        et_paid = make_input("المبلغ المدفوع (للدفع الجزئي)", "0")
        lines_lbl = make_label("البنود المضافة: لا يوجد", size_sp=12, color=C_DARK, height_dp=72)

        def _refresh_lines():
            if not self.draft_lines:
                lines_lbl.text = ar("البنود المضافة: لا يوجد")
                return
            total = sum(parse_decimal(l["quantity"]) * parse_decimal(l["unit_price"]) for l in self.draft_lines)
            summary = " | ".join(f"{l['item_name']} ×{l['quantity']}" for l in self.draft_lines)
            lines_lbl.text = ar(f"{summary}\nالإجمالي المبدئي: {money_str(total)}")

        def _add_line(_b):
            free_name = et_free_name.text.strip()
            selected_item = None
            raw_choice = spinner_value(sp_item)
            if not free_name and raw_choice.startswith("#"):
                item_id = int(raw_choice.split(":", 1)[0][1:])
                selected_item = next((x for x in items if x["id"] == item_id), None)
            if free_name:
                name = free_name
                unit = "حبة"
                price = et_price.text.strip() or "0"
                item_id_val = None
            elif selected_item:
                name = selected_item["name"]
                unit = selected_item["unit"]
                default_p = selected_item["cost_price"] if "شراء" in spinner_value(sp_type) else selected_item["sale_price"]
                price = et_price.text.strip() or default_p
                item_id_val = selected_item["id"]
            else:
                show_message("تنبيه", "يرجى اختيار صنف أو كتابة اسم صنف حر")
                return
            try:
                q = parse_decimal(et_qty.text, "الكمية", allow_zero=False)
                p = parse_decimal(price, "السعر", allow_zero=True)
            except ValueError as err:
                show_message("خطأ", str(err), True)
                return
            self.draft_lines.append({"item_id": item_id_val, "item_name": name, "unit": unit, "quantity": qty_str(q), "unit_price": money_str(p)})
            et_free_name.text = ""
            et_price.text = ""
            et_qty.text = "1"
            _refresh_lines()

        popup = Popup(title=ar("إنشاء فاتورة جديدة"), title_font=FONT_NAME, content=scroll, size_hint=(0.96, 0.92))

        for w in (sp_type, sp_pay, sp_party, sp_item, et_free_name, et_qty, et_price, make_button("+ إضافة بند للفاتورة", bg=C_PRIMARY, height_dp=40, on_press=_add_line), lines_lbl, et_discount, et_paid):
            box.add_widget(w)

        def _submit(_b):
            if self._saving:
                return
            self._saving = True
            t_raw = spinner_value(sp_type)
            inv_type = "purchase" if "شراء" in t_raw else ("free" if "حرة" in t_raw else "sale")
            p_raw = spinner_value(sp_pay)
            pay_method = "credit" if "آجل" in p_raw else ("partial" if "جزئي" in p_raw else "cash")
            party_raw = spinner_value(sp_party)
            cid = int(party_raw.split("#", 1)[1].split(":", 1)[0]) if party_raw.startswith("عميل#") else None
            sid = int(party_raw.split("#", 1)[1].split(":", 1)[0]) if party_raw.startswith("مورد#") else None
            lines_copy = list(self.draft_lines)
            disc_val = et_discount.text
            paid_val = et_paid.text if pay_method == "partial" else None
            token = self.draft_token

            def _op():
                return self.repo().create_invoice(
                    invoice_type=inv_type,
                    lines=lines_copy,
                    payment_method=pay_method,
                    customer_id=cid,
                    supplier_id=sid,
                    discount=disc_val,
                    paid_amount=paid_val,
                    request_token=token,
                )

            def _ok(inv):
                self._saving = False
                popup.dismiss()
                self.reload()
                self._open_invoice_detail(inv["id"])

            def _err(e):
                self._saving = False
                show_message("تعذر حفظ الفاتورة", str(e), True)

            run_async(_op, on_ok=_ok, on_err=_err)

        btns = BoxLayout(size_hint_y=None, height=dp(46), spacing=dp(6))
        btns.add_widget(make_button("إلغاء", bg=C_SLATE, fg=C_DARK, on_press=lambda _b: popup.dismiss()))
        btns.add_widget(make_button("حفظ الفاتورة", bg=C_GREEN, on_press=_submit))
        box.add_widget(btns)
        popup.open()

    def _open_invoice_detail(self, invoice_id: int):
        run_async(
            lambda: (self.repo().get_invoice_detail(invoice_id), self.repo().all_settings()),
            on_ok=lambda data: self._show_invoice_popup(*data),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )

    def _show_invoice_popup(self, inv: Dict, settings: Dict[str, str]):
        text = format_invoice_text(inv, settings)
        box = BoxLayout(orientation="vertical", padding=dp(8), spacing=dp(6))
        sc, inner = make_scrollable_list()
        inner.add_widget(make_label(text, size_sp=12.5, halign="right"))
        box.add_widget(sc)

        popup = Popup(title=ar(inv["invoice_number"]), title_font=FONT_NAME, content=box, size_hint=(0.95, 0.85))
        actions = GridLayout(cols=2, size_hint_y=None, height=dp(96), spacing=dp(6))

        def _pdf(_b):
            run_async(
                lambda: generate_invoice_pdf(inv, settings, self.export_dir(), self.font_path()),
                on_ok=lambda path: show_message("PDF", f"تم تجهيز الملف:\n{path}"),
                on_err=lambda e: show_message("PDF", str(e), True),
            )

        def _wa(_b):
            def _op():
                pdf = ""
                try:
                    pdf = generate_invoice_pdf(inv, settings, self.export_dir(), self.font_path())
                except Exception:
                    pdf = ""
                return share_invoice_via_whatsapp(inv, settings, pdf)

            run_async(_op, on_ok=lambda res: show_message("مشاركة", res[1], not res[0]), on_err=lambda e: show_message("مشاركة", str(e), True))

        def _print(_b):
            run_async(
                lambda: print_invoice_bluetooth(inv, settings, self.font_path()),
                on_ok=lambda res: show_message("الطباعة", res[1], not res[0]),
                on_err=lambda e: show_message("الطباعة", str(e), True),
            )

        actions.add_widget(make_button("تصدير PDF", bg=C_PRIMARY, height_dp=44, on_press=_pdf))
        actions.add_widget(make_button("مشاركة WhatsApp", bg=C_GREEN, height_dp=44, on_press=_wa))
        actions.add_widget(make_button("طباعة Bluetooth", bg=C_DARK, height_dp=44, on_press=_print))
        actions.add_widget(make_button("إغلاق", bg=C_SLATE, fg=C_DARK, height_dp=44, on_press=lambda _b: popup.dismiss()))
        box.add_widget(actions)
        popup.open()


class PartiesScreen(BaseGroceryScreen):
    """Reusable screen for Customers (party_type='customer') and Suppliers (party_type='supplier')."""

    def __init__(self, party_type: str = "customer", **kwargs):
        super().__init__(**kwargs)
        self.party_type = party_type
        title = "العملاء" if party_type == "customer" else "الموردون"
        add_txt = "+ عميل" if party_type == "customer" else "+ مورد"

        root = BoxLayout(orientation="vertical", padding=dp(6), spacing=dp(4))
        root.add_widget(make_header(title, on_back=lambda _b: self.go("home"), action_text=add_txt, on_action=lambda _b: self._open_party_form(None)))

        s_row = BoxLayout(size_hint_y=None, height=dp(42), spacing=dp(6))
        self.search_input = make_input("بحث بالاسم أو الهاتف", height_dp=40)
        btn = make_button("بحث", height_dp=40, size_sp=13, on_press=lambda _b: self.reload())
        btn.size_hint_x = None
        btn.width = dp(64)
        s_row.add_widget(btn)
        s_row.add_widget(self.search_input)
        root.add_widget(s_row)

        scroll, self.list_box = make_scrollable_list()
        root.add_widget(scroll)
        self.add_widget(root)

    def on_pre_enter(self, *_args):
        self.reload()

    def reload(self):
        q = self.search_input.text.strip()
        def _op():
            rows = self.repo().list_customers(q) if self.party_type == "customer" else self.repo().list_suppliers(q)
            return rows, self.repo().get_setting("currency_symbol", "ر.ي")

        run_async(_op, on_ok=lambda data: self._render(data[0], data[1]), on_err=lambda e: show_message("خطأ", str(e), True))

    def _render(self, rows: List[Dict], cur: str):
        self.list_box.clear_widgets()
        if not rows:
            self.list_box.add_widget(make_label("لا توجد بيانات مسجلة بعد", color=C_MUTED, halign="center", height_dp=60))
            return
        for row in rows:
            phone = row.get("phone") or "بدون هاتف"
            txt = f"{row['name']} ({phone})\nالرصيد: {format_money(row['current_balance'], cur)}"
            self.list_box.add_widget(
                make_button(txt, bg=C_SLATE, fg=C_TEXT, height_dp=54, size_sp=12.5, on_press=lambda _b, r=row: self._open_party_actions(r))
            )

    def _open_party_actions(self, row: Dict):
        box = BoxLayout(orientation="vertical", padding=dp(10), spacing=dp(6))
        is_cust = self.party_type == "customer"
        popup = Popup(title=ar(row["name"]), title_font=FONT_NAME, content=box, size_hint=(0.92, None), height=dp(290))
        box.add_widget(make_button("تعديل البيانات", bg=C_PRIMARY, on_press=lambda _b: (popup.dismiss(), self._open_party_form(row))))
        box.add_widget(
            make_button(
                "تسجيل سند قبض (تحصيل)" if is_cust else "تسجيل سند صرف (سداد)",
                bg=C_GREEN,
                on_press=lambda _b: (popup.dismiss(), self._open_payment_form(row)),
            )
        )
        box.add_widget(
            make_button(
                "كشف الحساب",
                bg=C_DARK,
                on_press=lambda _b: (popup.dismiss(), self._show_statement(row)),
            )
        )
        box.add_widget(make_button("إغلاق", bg=C_SLATE, fg=C_DARK, on_press=lambda _b: popup.dismiss()))
        popup.open()

    def _open_party_form(self, existing: Optional[Dict]):
        is_cust = self.party_type == "customer"
        box = BoxLayout(orientation="vertical", padding=dp(10), spacing=dp(6))
        et_name = make_input("الاسم", existing["name"] if existing else "")
        et_phone = make_input("رقم الهاتف", existing.get("phone") or "" if existing else "")
        et_opening = make_input("رصيد افتتاحي", "0")
        box.add_widget(et_name)
        box.add_widget(et_phone)
        if not existing:
            box.add_widget(et_opening)

        popup = Popup(
            title=ar(("تعديل " if existing else "إضافة ") + ("عميل" if is_cust else "مورد")),
            title_font=FONT_NAME,
            content=box,
            size_hint=(0.92, None),
            height=dp(280),
        )
        btns = BoxLayout(size_hint_y=None, height=dp(44), spacing=dp(6))
        btns.add_widget(make_button("إلغاء", bg=C_SLATE, fg=C_DARK, on_press=lambda _b: popup.dismiss()))

        def _save(_b):
            name, phone, opening = et_name.text, et_phone.text, et_opening.text

            def _op():
                if is_cust:
                    return self.repo().update_customer(existing["id"], name, phone) if existing else self.repo().add_customer(name, phone, opening_balance=opening)
                return self.repo().update_supplier(existing["id"], name, phone) if existing else self.repo().add_supplier(name, phone, opening_balance=opening)

            run_async(_op, on_ok=lambda _r: (popup.dismiss(), self.reload()), on_err=lambda e: show_message("خطأ", str(e), True))

        btns.add_widget(make_button("حفظ", bg=C_GREEN, on_press=_save))
        box.add_widget(btns)
        popup.open()

    def _open_payment_form(self, row: Dict):
        is_cust = self.party_type == "customer"
        token = self.repo().new_request_token()
        box = BoxLayout(orientation="vertical", padding=dp(10), spacing=dp(6))
        et_amt = make_input("المبلغ")
        et_notes = make_input("ملاحظات (اختياري)")
        box.add_widget(et_amt)
        box.add_widget(et_notes)
        popup = Popup(
            title=ar(("سند قبض من " if is_cust else "سند صرف إلى ") + row["name"]),
            title_font=FONT_NAME,
            content=box,
            size_hint=(0.92, None),
            height=dp(250),
        )

        def _save(_b):
            amt, notes = et_amt.text, et_notes.text
            def _op():
                if is_cust:
                    return self.repo().record_customer_payment(row["id"], amt, notes, request_token=token)
                return self.repo().record_supplier_payment(row["id"], amt, notes, request_token=token)

            run_async(_op, on_ok=lambda _r: (popup.dismiss(), self.reload(), show_message("نجاح", "تم تسجيل السند بنجاح")), on_err=lambda e: show_message("خطأ", str(e), True))

        box.add_widget(make_button("حفظ السند", bg=C_GREEN, on_press=_save))
        popup.open()

    def _show_statement(self, row: Dict):
        run_async(
            lambda: self.repo().party_statement(self.party_type, row["id"]),
            on_ok=lambda txs: show_message(
                f"كشف حساب: {row['name']}",
                "\n".join(f"{t['tx_date']} | {t['description']} | {t['amount']} (بعد: {t['balance_after']})" for t in txs) if txs else "لا توجد حركات مسجلة",
            ),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )
