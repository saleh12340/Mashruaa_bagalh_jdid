"""Main entry point for بقالة العزي للمواد الغذائية (Python 3 + Kivy + SQLite).

Offline native Kivy UI with zero browser engine or cloud dependency.
"""

import os
import sys

# Ensure parent dir is importable when launched from kivy_app/ by Buildozer/p4a.
_APP_DIR = os.path.dirname(os.path.abspath(__file__))
_PARENT_DIR = os.path.dirname(_APP_DIR)
if _PARENT_DIR not in sys.path:
    sys.path.insert(0, _PARENT_DIR)

from kivy.app import App  # noqa: E402
from kivy.core.text import LabelBase  # noqa: E402
from kivy.core.window import Window  # noqa: E402
from kivy.metrics import dp  # noqa: E402
from kivy.uix.boxlayout import BoxLayout  # noqa: E402
from kivy.uix.popup import Popup  # noqa: E402
from kivy.uix.screenmanager import NoTransition, ScreenManager  # noqa: E402

from kivy_app.core.arabic_text import ar  # noqa: E402
from kivy_app.data.database import Database  # noqa: E402
from kivy_app.data.repository import GroceryRepository  # noqa: E402
from kivy_app.ui.extra_screens import (  # noqa: E402
    BackupScreen,
    CashExpensesScreen,
    DebtsScreen,
    ReportsScreen,
    SettingsScreen,
)
from kivy_app.ui.helpers import C_BG, C_PRIMARY, FONT_NAME, make_button, make_input, make_label, show_message  # noqa: E402
from kivy_app.ui.screens import HomeScreen, InvoicesScreen, ItemsScreen, PartiesScreen  # noqa: E402


class AlIzziApp(App):
    title = "Ruboto Ruby Test"

    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        self.db = None
        self.repo = None
        self.font_path = os.path.join(_APP_DIR, "assets", "amiri.ttf")
        self.backup_dir = ""
        self.export_dir = ""

    def build(self):
        Window.clearcolor = C_BG
        if os.path.isfile(self.font_path):
            LabelBase.register(name=FONT_NAME, fn_regular=self.font_path)

        data_dir = self.user_data_dir
        self.backup_dir = os.path.join(data_dir, "backups")
        self.export_dir = os.path.join(data_dir, "exports")
        db_path = Database.default_path(data_dir)
        self.db = Database(db_path)
        self.repo = GroceryRepository(self.db)

        sm = ScreenManager(transition=NoTransition())
        sm.add_widget(HomeScreen(name="home"))
        sm.add_widget(ItemsScreen(name="items"))
        sm.add_widget(InvoicesScreen(name="invoices"))
        sm.add_widget(PartiesScreen(party_type="customer", name="customers"))
        sm.add_widget(PartiesScreen(party_type="supplier", name="suppliers"))
        sm.add_widget(CashExpensesScreen(name="cash"))
        sm.add_widget(DebtsScreen(name="debts"))
        sm.add_widget(ReportsScreen(name="reports"))
        sm.add_widget(BackupScreen(name="backup"))
        sm.add_widget(SettingsScreen(name="settings"))

        if self.repo.has_pin():
            self._show_pin_gate()
        return sm

    def _show_pin_gate(self):
        box = BoxLayout(orientation="vertical", padding=dp(12), spacing=dp(8))
        et_pin = make_input("أدخل رمز القفل", password=True)
        box.add_widget(make_label("التطبيق محمي برمز سري", halign="center"))
        box.add_widget(et_pin)
        popup = Popup(
            title=ar("فتح التطبيق"),
            title_font=FONT_NAME,
            content=box,
            size_hint=(0.88, None),
            height=dp(230),
            auto_dismiss=False,
        )

        def _unlock(_b):
            if self.repo.verify_pin(et_pin.text):
                popup.dismiss()
            else:
                show_message("خطأ", "رمز القفل غير صحيح", True)

        box.add_widget(make_button("دخول", bg=C_PRIMARY, on_press=_unlock))
        popup.open()

    def on_stop(self):
        if self.db is not None:
            self.db.close()


if __name__ == "__main__":
    AlIzziApp().run()
