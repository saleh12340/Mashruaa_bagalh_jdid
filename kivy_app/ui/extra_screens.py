"""Secondary operational Kivy screens: Cash/Expenses, Debts, Reports, Backup/Restore, Settings/Printer."""

from typing import Dict, List

from kivy.metrics import dp
from kivy.uix.boxlayout import BoxLayout
from kivy.uix.popup import Popup

from kivy_app.core.arabic_text import ar
from kivy_app.core.money import format_money
from kivy_app.services.export_print import list_paired_bluetooth_printers
from kivy_app.ui.helpers import (
    C_AMBER,
    C_DARK,
    C_GREEN,
    C_MUTED,
    C_PRIMARY,
    C_RED,
    C_SLATE,
    C_TEXT,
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
from kivy_app.ui.screens import BaseGroceryScreen


class CashExpensesScreen(BaseGroceryScreen):
    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        root = BoxLayout(orientation="vertical", padding=dp(6), spacing=dp(4))
        root.add_widget(make_header("الصندوق والمصروفات", on_back=lambda _b: self.go("home"), action_text="+ مصروف", on_action=lambda _b: self._open_expense_form()))
        self.summary_lbl = make_label("جاري التحميل...", size_sp=13, color=C_DARK, bold=True, height_dp=42)
        root.add_widget(self.summary_lbl)
        root.add_widget(make_button("+ حركة صندوق يدوية (رصيد افتتاحي / إيداع / سحب)", bg=C_PRIMARY, height_dp=42, size_sp=12.5, on_press=lambda _b: self._open_cash_form()))
        scroll, self.list_box = make_scrollable_list()
        root.add_widget(scroll)
        self.add_widget(root)

    def on_pre_enter(self, *_args):
        self.reload()

    def reload(self):
        run_async(
            lambda: (self.repo().cash_summary(), self.repo().get_setting("currency_symbol", "ر.ي")),
            on_ok=lambda data: self._render(data[0], data[1]),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )

    def _render(self, cash: Dict, cur: str):
        self.summary_lbl.text = ar(
            f"الرصيد: {format_money(cash['balance'], cur)} | وارد: {cash['total_inflow']} | صادر: {cash['total_outflow']}"
        )
        self.list_box.clear_widgets()
        for e in cash["entries"]:
            sign = "+" if e["entry_type"] in ("opening", "inflow") else "-"
            self.list_box.add_widget(
                make_label(f"{e['entry_date']} | {e['description']} | {sign}{format_money(e['amount'], cur)}", size_sp=12.5, height_dp=34)
            )

    def _open_expense_form(self):
        token = self.repo().new_request_token()
        box = BoxLayout(orientation="vertical", padding=dp(10), spacing=dp(6))
        et_cat = make_input("فئة المصروف (مثال: كهرباء، إيجار)")
        et_amt = make_input("المبلغ")
        et_desc = make_input("تفاصيل (اختياري)")
        for w in (et_cat, et_amt, et_desc):
            box.add_widget(w)
        popup = Popup(title=ar("تسجيل مصروف"), title_font=FONT_NAME, content=box, size_hint=(0.92, None), height=dp(280))
        box.add_widget(
            make_button(
                "حفظ المصروف",
                bg=C_RED,
                on_press=lambda _b: run_async(
                    lambda: self.repo().add_expense(et_cat.text, et_amt.text, et_desc.text, request_token=token),
                    on_ok=lambda _r: (popup.dismiss(), self.reload()),
                    on_err=lambda e: show_message("خطأ", str(e), True),
                ),
            )
        )
        popup.open()

    def _open_cash_form(self):
        box = BoxLayout(orientation="vertical", padding=dp(10), spacing=dp(6))
        sp = make_spinner(["رصيد افتتاحي", "إيداع نقدي", "سحب نقدي"])
        et_amt = make_input("المبلغ")
        et_desc = make_input("البيان")
        for w in (sp, et_amt, et_desc):
            box.add_widget(w)
        popup = Popup(title=ar("حركة صندوق يدوية"), title_font=FONT_NAME, content=box, size_hint=(0.92, None), height=dp(280))

        def _save(_b):
            raw = spinner_value(sp)
            etype = "opening" if "افتتاحي" in raw else ("outflow" if "سحب" in raw else "inflow")
            run_async(
                lambda: self.repo().add_manual_cash_entry(etype, et_amt.text, et_desc.text),
                on_ok=lambda _r: (popup.dismiss(), self.reload()),
                on_err=lambda e: show_message("خطأ", str(e), True),
            )

        box.add_widget(make_button("حفظ", bg=C_GREEN, on_press=_save))
        popup.open()


class DebtsScreen(BaseGroceryScreen):
    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        root = BoxLayout(orientation="vertical", padding=dp(6), spacing=dp(4))
        root.add_widget(make_header("الديون والمستحقات", on_back=lambda _b: self.go("home")))
        self.summary_lbl = make_label("جاري التحميل...", size_sp=13, color=C_RED, bold=True, height_dp=38)
        root.add_widget(self.summary_lbl)
        scroll, self.list_box = make_scrollable_list()
        root.add_widget(scroll)
        self.add_widget(root)

    def on_pre_enter(self, *_args):
        run_async(
            lambda: (self.repo().debts_summary(), self.repo().get_setting("currency_symbol", "ر.ي")),
            on_ok=lambda data: self._render(data[0], data[1]),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )

    def _render(self, debts: Dict, cur: str):
        self.summary_lbl.text = ar(
            f"لنا عند العملاء: {format_money(debts['total_receivable'], cur)} | علينا للموردين: {format_money(debts['total_payable'], cur)}"
        )
        self.list_box.clear_widgets()
        self.list_box.add_widget(make_label("— ديون العملاء —", color=C_DARK, bold=True, height_dp=28))
        if not debts["customers"]:
            self.list_box.add_widget(make_label("لا توجد ديون عملاء حالياً", color=C_MUTED, height_dp=30))
        for c in debts["customers"]:
            self.list_box.add_widget(make_label(f"{c['name']}: {format_money(c['current_balance'], cur)}", height_dp=30))

        self.list_box.add_widget(make_label("— مستحقات الموردين —", color=C_AMBER, bold=True, height_dp=28))
        if not debts["suppliers"]:
            self.list_box.add_widget(make_label("لا توجد مستحقات موردين حالياً", color=C_MUTED, height_dp=30))
        for s in debts["suppliers"]:
            self.list_box.add_widget(make_label(f"{s['name']}: {format_money(s['current_balance'], cur)}", height_dp=30))


class ReportsScreen(BaseGroceryScreen):
    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        root = BoxLayout(orientation="vertical", padding=dp(6), spacing=dp(4))
        root.add_widget(make_header("التقارير وسجل العمليات", on_back=lambda _b: self.go("home")))
        scroll, self.list_box = make_scrollable_list()
        root.add_widget(scroll)
        self.add_widget(root)

    def on_pre_enter(self, *_args):
        run_async(
            lambda: (self.repo().financial_report(), self.repo().get_setting("currency_symbol", "ر.ي")),
            on_ok=lambda data: self._render(data[0], data[1]),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )

    def _render(self, rep: Dict, cur: str):
        self.list_box.clear_widgets()
        summary = (
            f"إجمالي المبيعات: {format_money(rep['total_sales'], cur)}\n"
            f"المبيعات الحرة: {format_money(rep['total_free_sales'], cur)}\n"
            f"إجمالي المشتريات: {format_money(rep['total_purchases'], cur)}\n"
            f"إجمالي المصروفات: {format_money(rep['total_expenses'], cur)}\n"
            f"صافي التدفق: {format_money(rep['net_cashflow'], cur)}\n"
            f"قيمة المخزون (تكلفة): {format_money(rep['stock_cost_value'], cur)}\n"
            f"قيمة المخزون (بيع): {format_money(rep['stock_sale_value'], cur)}"
        )
        self.list_box.add_widget(make_label(summary, size_sp=13, color=C_DARK, bold=True, height_dp=160))
        self.list_box.add_widget(make_label("— أحدث العمليات المسجلة —", color=C_PRIMARY, bold=True, height_dp=28))
        for log in rep["operations_log"]:
            self.list_box.add_widget(make_label(f"{log['tx_date']} | {log['description']} | {log['amount']}", size_sp=12, height_dp=32))


class BackupScreen(BaseGroceryScreen):
    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        root = BoxLayout(orientation="vertical", padding=dp(6), spacing=dp(6))
        root.add_widget(make_header("النسخ الاحتياطي والاستعادة", on_back=lambda _b: self.go("home")))
        root.add_widget(make_button("إنشاء نسخة احتياطية الآن", bg=C_GREEN, on_press=lambda _b: self._create_backup()))
        root.add_widget(make_button("فحص سلامة قاعدة البيانات", bg=C_PRIMARY, on_press=lambda _b: self._check_integrity()))
        scroll, self.list_box = make_scrollable_list()
        root.add_widget(scroll)
        self.add_widget(root)

    def _backup_dir(self) -> str:
        from kivy.app import App
        return App.get_running_app().backup_dir

    def on_pre_enter(self, *_args):
        self.reload()

    def reload(self):
        run_async(
            lambda: self.db().list_backups(self._backup_dir()),
            on_ok=lambda files: self._render(files),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )

    def _render(self, files: List):
        self.list_box.clear_widgets()
        if not files:
            self.list_box.add_widget(make_label("لا توجد نسخ احتياطية محفوظة بعد", color=C_MUTED, halign="center", height_dp=50))
            return
        for path, size_bytes, modified in files:
            name = path.split("/")[-1]
            self.list_box.add_widget(
                make_button(
                    f"{name}\n{modified} | {size_bytes} بايت — اضغط للاستعادة",
                    bg=C_SLATE,
                    fg=C_TEXT,
                    height_dp=54,
                    size_sp=12,
                    on_press=lambda _b, p=path, n=name: show_confirm(
                        "تأكيد الاستعادة",
                        f"سيتم أخذ نسخة أمان حالية ثم استعادة:\n{n}",
                        lambda: self._restore(p),
                    ),
                )
            )

    def _create_backup(self):
        run_async(
            lambda: self.db().backup_to_directory(self._backup_dir()),
            on_ok=lambda path: (self.reload(), show_message("تم النسخ الاحتياطي", f"حُفظت النسخة وتم التحقق منها:\n{path}")),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )

    def _restore(self, path: str):
        run_async(
            lambda: self.db().restore_from_file(path, self._backup_dir()),
            on_ok=lambda snap: (self.reload(), show_message("تمت الاستعادة", f"تمت الاستعادة بنجاح.\nنسخة الأمان السابقة:\n{snap}")),
            on_err=lambda e: show_message("تعذرت الاستعادة", str(e), True),
        )

    def _check_integrity(self):
        run_async(
            lambda: self.db().integrity_check(),
            on_ok=lambda rep: show_message(
                "فحص SQLite",
                f"النتيجة: {rep['quick_check']}\nالإصدار: {rep['schema_version']}\n"
                f"القيود FK: {'مفعلة' if rep['foreign_keys_enabled'] else 'معطلة'}\n"
                f"الجداول المفقودة: {len(rep['missing_tables'])}",
            ),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )


class SettingsScreen(BaseGroceryScreen):
    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        root = BoxLayout(orientation="vertical", padding=dp(6), spacing=dp(5))
        root.add_widget(make_header("الإعدادات والطابعة والأمان", on_back=lambda _b: self.go("home")))

        scroll, box = make_scrollable_list()
        self.et_store = make_input("اسم البقالة")
        self.et_currency = make_input("رمز العملة")
        self.sp_paper = make_spinner(["80mm", "58mm"])
        self.et_printer_name = make_input("اسم طابعة Bluetooth")
        self.et_printer_mac = make_input("عنوان MAC للطابعة (مثال AA:BB:CC:DD:EE:FF)")
        self.et_pin = make_input("تعيين/تغيير رمز قفل التطبيق (اختياري، 4+ أرقام)", password=True)

        for lbl_txt, widget in (
            ("اسم البقالة", self.et_store),
            ("العملة", self.et_currency),
            ("حجم ورق الطابعة الحرارية", self.sp_paper),
            ("اسم الطابعة المختارة", self.et_printer_name),
            ("عنوان MAC للطابعة", self.et_printer_mac),
        ):
            box.add_widget(make_label(lbl_txt, size_sp=13, color=C_DARK, bold=True, height_dp=26))
            box.add_widget(widget)

        box.add_widget(make_button("البحث عن طابعات Bluetooth المقترنة", bg=C_DARK, on_press=lambda _b: self._pick_printer()))
        box.add_widget(make_button("حفظ الإعدادات", bg=C_GREEN, on_press=lambda _b: self._save()))
        box.add_widget(make_label("حماية التطبيق برمز سري (مشفّر PBKDF2-SHA256)", size_sp=12.5, color=C_MUTED, height_dp=26))
        box.add_widget(self.et_pin)
        box.add_widget(make_button("حفظ رمز القفل", bg=C_PRIMARY, on_press=lambda _b: self._set_pin()))
        root.add_widget(scroll)
        self.add_widget(root)

    def on_pre_enter(self, *_args):
        run_async(
            lambda: self.repo().all_settings(),
            on_ok=lambda s: self._populate(s),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )

    def _populate(self, s: Dict[str, str]):
        self.et_store.text = s.get("store_name", "")
        self.et_currency.text = s.get("currency_symbol", "ر.ي")
        self.sp_paper.text = ar(s.get("printer_paper_width", "80mm"))
        self.et_printer_name.text = s.get("printer_name", "")
        self.et_printer_mac.text = s.get("printer_mac", "")

    def _pick_printer(self):
        devices = list_paired_bluetooth_printers()
        if not devices:
            show_message("Bluetooth", "لم يتم العثور على طابعات مقترنة (أو الجهاز ليس Android)")
            return
        box = BoxLayout(orientation="vertical", padding=dp(8), spacing=dp(6))
        popup = Popup(title=ar("اختر طابعة Bluetooth"), title_font=FONT_NAME, content=box, size_hint=(0.92, None), height=dp(300))
        for name, mac in devices:
            box.add_widget(
                make_button(
                    f"{name} ({mac})",
                    bg=C_SLATE,
                    fg=C_DARK,
                    on_press=lambda _b, n=name, m=mac: (
                        setattr(self.et_printer_name, "text", n),
                        setattr(self.et_printer_mac, "text", m),
                        popup.dismiss(),
                    ),
                )
            )
        popup.open()

    def _save(self):
        run_async(
            lambda: self.repo().save_settings(
                self.et_store.text,
                self.et_currency.text,
                spinner_value(self.sp_paper),
                free_invoice_deduct_stock=False,
                printer_name=self.et_printer_name.text,
                printer_mac=self.et_printer_mac.text,
            ),
            on_ok=lambda _s: show_message("تم الحفظ", "تم حفظ إعدادات البقالة والطابعة بنجاح"),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )

    def _set_pin(self):
        pin_val = self.et_pin.text
        run_async(
            lambda: self.repo().set_pin(pin_val),
            on_ok=lambda _r: (setattr(self.et_pin, "text", ""), show_message("الأمان", "تم حفظ رمز القفل مشفّراً بنجاح")),
            on_err=lambda e: show_message("خطأ", str(e), True),
        )
