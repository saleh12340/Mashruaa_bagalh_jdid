"""Shared Kivy RTL styling, colors, async threading helper, and compact dialogs."""

import threading
from typing import Callable, List, Optional, Tuple

from kivy.clock import Clock
from kivy.metrics import dp
from kivy.uix.boxlayout import BoxLayout
from kivy.uix.button import Button
from kivy.uix.label import Label
from kivy.uix.popup import Popup
from kivy.uix.scrollview import ScrollView
from kivy.uix.spinner import Spinner
from kivy.uix.textinput import TextInput
from kivy.utils import get_color_from_hex

from kivy_app.core.arabic_text import ar

FONT_NAME = "Amiri"

C_BG = get_color_from_hex("#F4F7FB")
C_WHITE = get_color_from_hex("#FFFFFF")
C_PRIMARY = get_color_from_hex("#1E6FEB")
C_DARK = get_color_from_hex("#0D3B7A")
C_GREEN = get_color_from_hex("#28A745")
C_RED = get_color_from_hex("#DC3545")
C_SLATE = get_color_from_hex("#E9EEF5")
C_TEXT = get_color_from_hex("#18222E")
C_MUTED = get_color_from_hex("#64748B")
C_BORDER = get_color_from_hex("#CBD5E1")
C_AMBER = get_color_from_hex("#BC6C00")


def run_async(fn: Callable, on_ok: Optional[Callable] = None, on_err: Optional[Callable] = None) -> None:
    """Execute heavy SQLite/PDF/Bluetooth work on a daemon thread without blocking UI."""
    def _worker():
        try:
            result = fn()
        except Exception as exc:
            if on_err is not None:
                Clock.schedule_once(lambda _dt, err=exc: on_err(err), 0)
            return
        if on_ok is not None:
            Clock.schedule_once(lambda _dt, res=result: on_ok(res), 0)

    threading.Thread(target=_worker, daemon=True).start()


def make_label(text: str, size_sp: float = 14, color=C_TEXT, bold: bool = False, halign: str = "right", height_dp: Optional[float] = None) -> Label:
    lbl = Label(
        text=ar(text),
        font_name=FONT_NAME,
        font_size=f"{size_sp}sp",
        color=color,
        bold=bold,
        halign=halign,
        valign="middle",
        markup=False,
    )
    if height_dp is not None:
        lbl.size_hint_y = None
        lbl.height = dp(height_dp)
    lbl.bind(size=lambda inst, val: setattr(inst, "text_size", (max(10, val[0] - dp(6)), None)))
    return lbl


def make_button(text: str, bg=C_PRIMARY, fg=C_WHITE, height_dp: float = 44, size_sp: float = 14, on_press=None) -> Button:
    btn = Button(
        text=ar(text),
        font_name=FONT_NAME,
        font_size=f"{size_sp}sp",
        background_normal="",
        background_color=bg,
        color=fg,
        size_hint_y=None,
        height=dp(height_dp),
        bold=True,
    )
    if on_press is not None:
        btn.bind(on_release=on_press)
    return btn


def make_input(hint: str, text: str = "", input_filter=None, password: bool = False, height_dp: float = 42) -> TextInput:
    ti = TextInput(
        text=str(text or ""),
        hint_text=ar(hint),
        font_name=FONT_NAME,
        font_size="14sp",
        multiline=False,
        password=password,
        halign="right",
        size_hint_y=None,
        height=dp(height_dp),
        background_color=C_WHITE,
        foreground_color=C_TEXT,
        padding=(dp(8), dp(8)),
    )
    if input_filter is not None:
        ti.input_filter = input_filter
    return ti


def make_spinner(values: List[str], default: str = "", height_dp: float = 42) -> Spinner:
    display_vals = [ar(v) for v in values]
    sp = Spinner(
        text=ar(default if default else (values[0] if values else "")),
        values=display_vals,
        font_name=FONT_NAME,
        font_size="13.5sp",
        size_hint_y=None,
        height=dp(height_dp),
        background_normal="",
        background_color=C_SLATE,
        color=C_DARK,
    )
    sp._raw_map = {ar(v): v for v in values}  # type: ignore[attr-defined]
    return sp


def spinner_value(sp: Spinner) -> str:
    return sp._raw_map.get(sp.text, sp.text)  # type: ignore[attr-defined]


def show_message(title: str, message: str, is_error: bool = False) -> None:
    box = BoxLayout(orientation="vertical", padding=dp(12), spacing=dp(10))
    box.add_widget(make_label(message, size_sp=13.5, color=C_RED if is_error else C_TEXT, halign="right"))
    popup = Popup(
        title=ar(title),
        title_font=FONT_NAME,
        content=box,
        size_hint=(0.92, None),
        height=dp(210),
        auto_dismiss=True,
    )
    box.add_widget(make_button("حسناً", bg=C_RED if is_error else C_PRIMARY, on_press=lambda _b: popup.dismiss()))
    popup.open()


def show_confirm(title: str, message: str, on_confirm: Callable[[], None]) -> None:
    box = BoxLayout(orientation="vertical", padding=dp(12), spacing=dp(10))
    box.add_widget(make_label(message, size_sp=13.5, halign="right"))
    btns = BoxLayout(size_hint_y=None, height=dp(44), spacing=dp(8))
    popup = Popup(
        title=ar(title),
        title_font=FONT_NAME,
        content=box,
        size_hint=(0.92, None),
        height=dp(220),
        auto_dismiss=False,
    )
    btns.add_widget(make_button("إلغاء", bg=C_SLATE, fg=C_DARK, on_press=lambda _b: popup.dismiss()))
    btns.add_widget(
        make_button(
            "تأكيد",
            bg=C_RED,
            on_press=lambda _b: (popup.dismiss(), on_confirm()),
        )
    )
    box.add_widget(btns)
    popup.open()


def make_header(title: str, on_back=None, action_text: str = "", on_action=None) -> BoxLayout:
    bar = BoxLayout(orientation="horizontal", size_hint_y=None, height=dp(48), spacing=dp(6), padding=(dp(6), dp(4)))
    if on_action and action_text:
        act = make_button(action_text, bg=C_GREEN, height_dp=40, size_sp=13, on_press=on_action)
        act.size_hint_x = None
        act.width = dp(86)
        bar.add_widget(act)
    lbl = make_label(title, size_sp=16, color=C_DARK, bold=True, halign="right")
    bar.add_widget(lbl)
    if on_back is not None:
        back = make_button("رجوع", bg=C_SLATE, fg=C_DARK, height_dp=40, size_sp=13, on_press=on_back)
        back.size_hint_x = None
        back.width = dp(70)
        bar.add_widget(back)
    return bar


def make_scrollable_list() -> Tuple[ScrollView, BoxLayout]:
    scroll = ScrollView(do_scroll_x=False, bar_width=dp(4))
    container = BoxLayout(orientation="vertical", spacing=dp(6), padding=(dp(6), dp(4)), size_hint_y=None)
    container.bind(minimum_height=container.setter("height"))
    scroll.add_widget(container)
    return scroll, container
