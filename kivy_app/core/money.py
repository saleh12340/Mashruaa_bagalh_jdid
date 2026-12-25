from decimal import Decimal, InvalidOperation, ROUND_HALF_UP

ARABIC_TO_ENGLISH = str.maketrans("٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹", "01234567890123456789")
TWO_PLACES = Decimal("0.01")
THREE_PLACES = Decimal("0.001")
ZERO = Decimal("0.00")


def english_digits(value) -> str:
    """Convert Arabic-Indic and Persian digits to standard ASCII 0-9."""
    if value is None:
        return ""
    return str(value).translate(ARABIC_TO_ENGLISH).strip()


def parse_decimal(value, field_label: str = "القيمة", allow_zero: bool = True, allow_negative: bool = False) -> Decimal:
    """Safely parse a Decimal value from user input without ever using float."""
    raw = english_digits(value).replace(",", "")
    if raw == "":
        if allow_zero:
            return ZERO
        raise ValueError(f"يرجى إدخال {field_label} بشكل صحيح")
    try:
        dec = Decimal(raw)
    except InvalidOperation as exc:
        raise ValueError(f"يرجى إدخال {field_label} رقمي صحيح") from exc

    if not dec.is_finite():
        raise ValueError(f"{field_label} غير صالح")
    if not allow_negative and dec < ZERO:
        raise ValueError(f"{field_label} لا يمكن أن يكون سالباً")
    if not allow_zero and dec == ZERO:
        raise ValueError(f"{field_label} يجب أن يكون أكبر من صفر")
    return dec


def round_money(value) -> Decimal:
    dec = value if isinstance(value, Decimal) else parse_decimal(value, "المبلغ", allow_zero=True, allow_negative=True)
    return dec.quantize(TWO_PLACES, rounding=ROUND_HALF_UP)


def round_qty(value) -> Decimal:
    dec = value if isinstance(value, Decimal) else parse_decimal(value, "الكمية", allow_zero=True, allow_negative=True)
    return dec.quantize(THREE_PLACES, rounding=ROUND_HALF_UP)


def money_str(value) -> str:
    return f"{round_money(value):.2f}"


def qty_str(value) -> str:
    formatted = f"{round_qty(value):.3f}"
    if "." in formatted:
        formatted = formatted.rstrip("0").rstrip(".")
    return formatted or "0"


def format_money(value, currency: str = "ر.ي") -> str:
    cur = (currency or "").strip()
    amount = money_str(value)
    return f"{amount} {cur}" if cur else amount
