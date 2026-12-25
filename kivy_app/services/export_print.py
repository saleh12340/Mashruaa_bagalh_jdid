"""Offline PDF export, WhatsApp/Android share, and Bluetooth ESC/POS printing.

- On Android, PDF export uses the native Android SDK `android.graphics.pdf.PdfDocument`
  via pyjnius with bundled Amiri.ttf (zero ReportLab / zero hg.reportlab.com dependency,
  native HarfBuzz Arabic RTL shaping and ligatures).
- On desktop Python, falls back to ReportLab if installed (never required for Android APK).
- Thermal printing renders Arabic receipts as monochrome raster bitmaps (GS v 0)
  via Pillow + Amiri.ttf for 58mm/80mm Bluetooth ESC/POS printers.
"""

import os
from pathlib import Path
from typing import Dict, List, Tuple

from kivy_app.core.arabic_text import ar
from kivy_app.core.money import format_money

SPP_UUID = "00001101-0000-1000-8000-00805F9B34FB"

INVOICE_TYPE_LABELS = {
    "sale": "فاتورة بيع",
    "purchase": "فاتورة شراء",
    "free": "فاتورة بيع حرة (بدون خصم مخزون)",
    "quick_receipt": "سند سريع",
}

PAYMENT_LABELS = {
    "cash": "نقداً",
    "credit": "آجل",
    "partial": "دفع جزئي",
    "free": "حر",
}


def format_invoice_text(invoice: Dict, settings: Dict[str, str]) -> str:
    """Create a clean UTF-8 Arabic receipt text for preview, PDF, or WhatsApp."""
    store = settings.get("store_name", "بقالة العزي للمواد الغذائية")
    currency = settings.get("currency_symbol", "ر.ي")
    inv_type = INVOICE_TYPE_LABELS.get(invoice.get("invoice_type", ""), invoice.get("invoice_type", ""))
    pay_method = PAYMENT_LABELS.get(invoice.get("payment_method", ""), invoice.get("payment_method", ""))
    party = invoice.get("customer_name") or invoice.get("supplier_name") or "عميل نقدي"

    lines = [
        store,
        "--------------------------------",
        f"{inv_type} | {invoice.get('invoice_number', '')}",
        f"التاريخ: {invoice.get('invoice_date', '')}",
        f"الطرف: {party}",
        f"طريقة الدفع: {pay_method}",
        "--------------------------------",
    ]
    for item in invoice.get("lines", []):
        lines.append(
            f"{item['item_name']} ({item['unit']}) | "
            f"{item['quantity']} × {item['unit_price']} = {format_money(item['line_total'], currency)}"
        )
    lines.extend(
        [
            "--------------------------------",
            f"الإجمالي الفرعي: {format_money(invoice.get('subtotal', '0.00'), currency)}",
            f"الخصم: {format_money(invoice.get('discount', '0.00'), currency)}",
            f"الصافي: {format_money(invoice.get('total_amount', '0.00'), currency)}",
            f"المدفوع: {format_money(invoice.get('paid_amount', '0.00'), currency)}",
            f"المتبقي: {format_money(invoice.get('remaining_amount', '0.00'), currency)}",
        ]
    )
    if invoice.get("notes"):
        lines.append(f"ملاحظات: {invoice['notes']}")
    lines.append("شكراً لتعاملكم معنا")
    return "\n".join(lines)


def _is_android() -> bool:
    try:
        from kivy.utils import platform  # type: ignore
        return platform == "android"
    except Exception:
        return False


def _generate_pdf_android_native(text: str, pdf_path: str, font_path: str) -> str:
    """Create an Arabic RTL PDF using Android's native PdfDocument API via pyjnius."""
    from jnius import autoclass  # type: ignore

    PdfDocument = autoclass("android.graphics.pdf.PdfDocument")
    PageInfoBuilder = autoclass("android.graphics.pdf.PdfDocument$PageInfo$Builder")
    Paint = autoclass("android.graphics.Paint")
    PaintAlign = autoclass("android.graphics.Paint$Align")
    Color = autoclass("android.graphics.Color")
    Typeface = autoclass("android.graphics.Typeface")
    File = autoclass("java.io.File")
    FileOutputStream = autoclass("java.io.FileOutputStream")

    page_width = 595   # A4 width at 72 DPI
    page_height = 842  # A4 height at 72 DPI
    right_margin = page_width - 36
    top_start = 48
    bottom_limit = page_height - 48

    document = PdfDocument()
    out_stream = None
    try:
        paint = Paint()
        paint.setAntiAlias(True)
        paint.setColor(Color.BLACK)
        paint.setTextAlign(PaintAlign.RIGHT)
        if font_path and os.path.isfile(font_path):
            paint.setTypeface(Typeface.createFromFile(font_path))

        lines = text.split("\n")
        page_num = 1
        page_info = PageInfoBuilder(page_width, page_height, page_num).create()
        page = document.startPage(page_info)
        canvas = page.getCanvas()
        y = float(top_start)

        for idx, raw_line in enumerate(lines):
            is_header = idx == 0
            paint.setTextSize(18.0 if is_header else 12.0)
            step = 28.0 if is_header else 20.0
            if y > bottom_limit:
                document.finishPage(page)
                page_num += 1
                page_info = PageInfoBuilder(page_width, page_height, page_num).create()
                page = document.startPage(page_info)
                canvas = page.getCanvas()
                y = float(top_start)
            canvas.drawText(str(raw_line), float(right_margin), y, paint)
            y += step

        document.finishPage(page)

        target_file = File(pdf_path)
        parent = target_file.getParentFile()
        if parent is not None and not parent.exists():
            parent.mkdirs()
        out_stream = FileOutputStream(target_file)
        document.writeTo(out_stream)
        out_stream.flush()
        return pdf_path
    finally:
        if out_stream is not None:
            try:
                out_stream.close()
            except Exception:
                pass
        try:
            document.close()
        except Exception:
            pass


def generate_invoice_pdf(invoice: Dict, settings: Dict[str, str], output_dir: str, font_path: str) -> str:
    """Export an Arabic RTL PDF invoice using native Android PdfDocument (zero ReportLab on Android)."""
    Path(output_dir).mkdir(parents=True, exist_ok=True)
    safe_no = str(invoice.get("invoice_number", "invoice")).replace("/", "_")
    pdf_path = os.path.join(output_dir, f"{safe_no}.pdf")
    text = format_invoice_text(invoice, settings)

    if _is_android():
        return _generate_pdf_android_native(text, pdf_path, font_path)

    # Optional desktop-only fallback when reportlab is installed locally.
    try:
        from reportlab.lib.pagesizes import A4  # type: ignore
        from reportlab.pdfbase import pdfmetrics  # type: ignore
        from reportlab.pdfbase.ttfonts import TTFont  # type: ignore
        from reportlab.pdfgen import canvas  # type: ignore
    except ImportError as exc:
        raise RuntimeError(
            "على جهاز Android يعمل تصدير PDF تلقائياً عبر android.graphics.pdf.PdfDocument الأصلي دون الحاجة إلى ReportLab."
        ) from exc

    font_name = "Amiri"
    if font_path and os.path.isfile(font_path):
        if font_name not in pdfmetrics.getRegisteredFontNames():
            pdfmetrics.registerFont(TTFont(font_name, font_path))
    else:
        font_name = "Helvetica"

    c = canvas.Canvas(pdf_path, pagesize=A4)
    width, height = A4
    y = height - 48
    right_x = width - 42

    for idx, raw_line in enumerate(text.split("\n")):
        size = 16 if idx == 0 else 11
        c.setFont(font_name, size)
        c.drawRightString(right_x, y, ar(raw_line))
        y -= 24 if idx == 0 else 18
        if y < 48:
            c.showPage()
            y = height - 48

    c.save()
    return pdf_path


def share_invoice_via_whatsapp(invoice: Dict, settings: Dict[str, str], pdf_path: str = "") -> Tuple[bool, str]:
    """Share invoice text (and PDF URI on Android when FileProvider exists) via WhatsApp."""
    message = format_invoice_text(invoice, settings)
    if not _is_android():
        return False, "مشاركة WhatsApp متاحة على جهاز Android فقط؛ تم تجهيز نص الفاتورة."

    from jnius import autoclass  # type: ignore

    PythonActivity = autoclass("org.kivy.android.PythonActivity")
    Intent = autoclass("android.content.Intent")
    String = autoclass("java.lang.String")
    activity = PythonActivity.mActivity

    intent = Intent(Intent.ACTION_SEND)
    if pdf_path and os.path.isfile(pdf_path):
        File = autoclass("java.io.File")
        try:
            FileProvider = autoclass("androidx.core.content.FileProvider")
            authority = f"{activity.getPackageName()}.fileprovider"
            uri = FileProvider.getUriForFile(activity, authority, File(pdf_path))
            intent.setType("application/pdf")
            intent.putExtra(Intent.EXTRA_STREAM, uri)
            intent.putExtra(Intent.EXTRA_TEXT, String(message))
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        except Exception:
            intent.setType("text/plain")
            intent.putExtra(Intent.EXTRA_TEXT, String(message))
    else:
        intent.setType("text/plain")
        intent.putExtra(Intent.EXTRA_TEXT, String(message))

    pm = activity.getPackageManager()
    whatsapp_intent = Intent(intent)
    whatsapp_intent.setPackage("com.whatsapp")
    if whatsapp_intent.resolveActivity(pm) is not None:
        activity.startActivity(whatsapp_intent)
        return True, "تم فتح WhatsApp لمشاركة الفاتورة"

    chooser = Intent.createChooser(intent, String(ar("مشاركة الفاتورة")))
    activity.startActivity(chooser)
    return True, "تم فتح قائمة المشاركة"


def list_paired_bluetooth_printers() -> List[Tuple[str, str]]:
    """Return list of (name, mac_address) for paired Bluetooth devices on Android."""
    if not _is_android():
        return []
    from jnius import autoclass  # type: ignore

    BluetoothAdapter = autoclass("android.bluetooth.BluetoothAdapter")
    adapter = BluetoothAdapter.getDefaultAdapter()
    if adapter is None or not adapter.isEnabled():
        return []
    paired = adapter.getBondedDevices()
    result: List[Tuple[str, str]] = []
    iterator = paired.iterator()
    while iterator.hasNext():
        dev = iterator.next()
        result.append((str(dev.getName() or "طابعة Bluetooth"), str(dev.getAddress() or "")))
    return result


def build_escpos_raster_bytes(text: str, font_path: str, paper_width: str = "80mm") -> bytes:
    """Render Arabic text lines into ESC/POS GS v 0 monochrome raster bytes via Pillow."""
    try:
        from PIL import Image, ImageDraw, ImageFont  # type: ignore
    except ImportError as exc:
        raise RuntimeError("مكتبة Pillow غير متوفرة في هذه البيئة — مطلوبة لتحويل النص العربي إلى صورة للطابعة") from exc

    width_px = 384 if paper_width == "58mm" else 576
    font_size = 22 if paper_width == "58mm" else 26
    font = ImageFont.truetype(font_path, font_size) if font_path and os.path.isfile(font_path) else ImageFont.load_default()

    lines = text.split("\n")
    line_height = font_size + 10
    height_px = max(80, len(lines) * line_height + 24)

    img = Image.new("1", (width_px, height_px), color=1)
    draw = ImageDraw.Draw(img)
    y = 8
    for line in lines:
        shaped = ar(line)
        bbox = draw.textbbox((0, 0), shaped, font=font)
        text_w = bbox[2] - bbox[0]
        x = max(4, width_px - text_w - 8)
        draw.text((x, y), shaped, font=font, fill=0)
        y += line_height

    width_bytes = (width_px + 7) // 8
    pixels = img.load()
    raster = bytearray()
    for row in range(height_px):
        for byte_idx in range(width_bytes):
            val = 0
            for bit in range(8):
                px_x = byte_idx * 8 + bit
                if px_x < width_px and pixels[px_x, row] == 0:
                    val |= 1 << (7 - bit)
            raster.append(val)

    xL = width_bytes & 0xFF
    xH = (width_bytes >> 8) & 0xFF
    yL = height_px & 0xFF
    yH = (height_px >> 8) & 0xFF

    cmd = bytearray()
    cmd.extend(b"\x1b\x40")
    cmd.extend(bytes([0x1D, 0x76, 0x30, 0x00, xL, xH, yL, yH]))
    cmd.extend(raster)
    cmd.extend(b"\n\n\n\x1d\x56\x41\x00")
    return bytes(cmd)


def print_invoice_bluetooth(invoice: Dict, settings: Dict[str, str], font_path: str) -> Tuple[bool, str]:
    """Print Arabic invoice over Bluetooth RFCOMM SPP on Android."""
    mac = (settings.get("printer_mac") or "").strip()
    paper = settings.get("printer_paper_width", "80mm")
    text = format_invoice_text(invoice, settings)
    if not mac:
        return False, "يرجى اختيار طابعة Bluetooth وحفظها من شاشة الإعدادات أولاً"
    if not _is_android():
        return False, "الطباعة عبر Bluetooth متاحة على جهاز Android فقط"

    payload = build_escpos_raster_bytes(text, font_path, paper_width=paper)

    from jnius import autoclass  # type: ignore

    BluetoothAdapter = autoclass("android.bluetooth.BluetoothAdapter")
    UUID = autoclass("java.util.UUID")
    adapter = BluetoothAdapter.getDefaultAdapter()
    if adapter is None or not adapter.isEnabled():
        return False, "يرجى تفعيل Bluetooth على الهاتف أولاً"

    device = adapter.getRemoteDevice(mac)
    socket = device.createRfcommSocketToServiceRecord(UUID.fromString(SPP_UUID))
    try:
        socket.connect()
        out = socket.getOutputStream()
        out.write(payload)
        out.flush()
        return True, f"تمت طباعة {invoice.get('invoice_number', '')} بنجاح"
    finally:
        try:
            socket.close()
        except Exception:
            pass
