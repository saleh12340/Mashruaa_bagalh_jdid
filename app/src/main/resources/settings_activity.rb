require 'ruboto/activity'
require 'ruboto/widget'
require 'ruboto/toast'
require 'app_metrics'
require 'ui_theme'
require 'database_manager'

ruboto_import_widgets :Button, :EditText, :LinearLayout, :ScrollView, :TextView

class SettingsActivity
  def onCreate(bundle)
    super
    setTitle('الإعدادات — بقالة العزي')
    @db = DatabaseManager.new(self)
    load_initial_state(bundle)
    build_ui
    refresh_toggles
  rescue Exception => e
    AppMetrics.record_error('SettingsActivity.onCreate', e)
    UiTheme.render_error_screen(self, 'خطأ في الإعدادات', e)
  end

  def onSaveInstanceState(out_state)
    super
    return unless out_state

    out_state.putString('store_name', @store_input ? @store_input.getText.to_s : @store_name.to_s)
    out_state.putString('currency_symbol', @currency_input ? @currency_input.getText.to_s : @currency_symbol.to_s)
    out_state.putString('paper_width', @paper_width.to_s)
    out_state.putString('deduct_stock', @deduct_stock.to_s)
    out_state.putString('status_msg', @status_msg.to_s)
  end

  def onDestroy
    @db.close if @db
    super
  end

  private

  def load_initial_state(bundle)
    current = @db.all_settings
    if bundle
      @store_name = bundle.getString('store_name', current['store_name'])
      @currency_symbol = bundle.getString('currency_symbol', current['currency_symbol'])
      @paper_width = bundle.getString('paper_width', current['printer_paper_width'])
      @deduct_stock = bundle.getString('deduct_stock', current['free_invoice_deduct_stock'])
      @status_msg = bundle.getString('status_msg', '')
    else
      @store_name = current['store_name']
      @currency_symbol = current['currency_symbol']
      @paper_width = current['printer_paper_width']
      @deduct_stock = current['free_invoice_deduct_stock']
      @status_msg = ''
    end
  end

  def build_ui
    pad = UiTheme.dp(self, 16)
    gap = UiTheme.dp(self, 12)

    root = scroll_view(
      background_color: UiTheme::LIGHT_BG,
      fill_viewport: true
    ) do
      linear_layout(
        orientation: Java::android.widget.LinearLayout::VERTICAL,
        padding: [pad, pad, pad, UiTheme.dp(self, 24)],
        layout: { width: :match_parent, height: :wrap_content }
      ) do
        build_header_bar(gap)
        build_form_card(gap)
        build_diagnostics_card
      end
    end

    UiTheme.style_rtl(root, false)
    self.content_view = root
  end

  def build_header_bar(bottom_margin)
    header = linear_layout(
      orientation: Java::android.widget.LinearLayout::HORIZONTAL,
      gravity: Java::android.view.Gravity::CENTER_VERTICAL,
      padding: [UiTheme.dp(self, 14), UiTheme.dp(self, 14), UiTheme.dp(self, 14), UiTheme.dp(self, 14)],
      layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, bottom_margin] }
    ) do
      title_col = linear_layout(
        orientation: Java::android.widget.LinearLayout::VERTICAL,
        layout: { width: 0, height: :wrap_content, weight: 1.0, margins: [0, 0, UiTheme.dp(self, 10), 0] }
      ) do
        t = text_view(
          text: 'إعدادات البقالة والنظام',
          text_color: UiTheme::WHITE,
          text_size: 19.5,
          layout: { width: :match_parent, height: :wrap_content }
        )
        UiTheme.apply_font(t, self, true)
        UiTheme.style_rtl(t)

        sub = text_view(
          text: 'يتم الحفظ مباشرة في قاعدة بيانات SQLite',
          text_color: UiTheme::HEADER_SUBTEXT,
          text_size: 12.5,
          layout: { width: :match_parent, height: :wrap_content }
        )
        UiTheme.apply_font(sub, self, false)
        UiTheme.style_rtl(sub)
      end
      UiTheme.style_rtl(title_col, false)

      back_btn = button(
        text: 'رجوع',
        text_color: UiTheme::WHITE,
        text_size: 14.0,
        all_caps: false,
        min_height: UiTheme.dp(self, 48),
        padding: [UiTheme.dp(self, 16), UiTheme.dp(self, 8), UiTheme.dp(self, 16), UiTheme.dp(self, 8)],
        layout: { width: :wrap_content, height: :wrap_content }
      )
      back_btn.setBackground(UiTheme.rounded_drawable(self, UiTheme::PRIMARY_BLUE, 10))
      UiTheme.apply_font(back_btn, self, true)
      UiTheme.bind_click(back_btn, self) { finish }
    end
    header.setBackground(UiTheme.rounded_drawable(self, UiTheme::DARK_BLUE, 16))
    UiTheme.style_rtl(header, false)
  end

  def build_form_card(bottom_margin)
    pad = UiTheme.dp(self, 16)
    card = linear_layout(
      orientation: Java::android.widget.LinearLayout::VERTICAL,
      padding: [pad, pad, pad, pad],
      layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, bottom_margin] }
    ) do
      @store_input = labeled_input('اسم البقالة الظاهر في الواجهة والفواتير', @store_name, 'مثال: بقالة العزي للمواد الغذائية')
      @currency_input = labeled_input('رمز العملة الافتراضية', @currency_symbol, 'مثال: ر.ي')

      paper_lbl = section_label('عرض ورق الطابعة الحرارية (Bluetooth ESC/POS)')
      paper_row = linear_layout(
        orientation: Java::android.widget.LinearLayout::HORIZONTAL,
        layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 14)] }
      ) do
        @paper_58_btn = button(
          text: '58mm (ورق صغير)',
          text_size: 14.0,
          all_caps: false,
          min_height: UiTheme.dp(self, 48),
          layout: { width: 0, height: :wrap_content, weight: 1.0, margins: [0, 0, UiTheme.dp(self, 8), 0] }
        )
        UiTheme.apply_font(@paper_58_btn, self, true)
        UiTheme.bind_click(@paper_58_btn, self) { select_paper('58mm') }

        @paper_80_btn = button(
          text: '80mm (ورق قياسي)',
          text_size: 14.0,
          all_caps: false,
          min_height: UiTheme.dp(self, 48),
          layout: { width: 0, height: :wrap_content, weight: 1.0 }
        )
        UiTheme.apply_font(@paper_80_btn, self, true)
        UiTheme.bind_click(@paper_80_btn, self) { select_paper('80mm') }
      end
      UiTheme.style_rtl(paper_row, false)

      deduct_lbl = section_label('خصم المخزون عند إصدار الفاتورة الحرة')
      deduct_row = linear_layout(
        orientation: Java::android.widget.LinearLayout::HORIZONTAL,
        layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 16)] }
      ) do
        @deduct_yes_btn = button(
          text: 'نعم — خصم تلقائي',
          text_size: 13.5,
          all_caps: false,
          min_height: UiTheme.dp(self, 48),
          layout: { width: 0, height: :wrap_content, weight: 1.0, margins: [0, 0, UiTheme.dp(self, 8), 0] }
        )
        UiTheme.apply_font(@deduct_yes_btn, self, true)
        UiTheme.bind_click(@deduct_yes_btn, self) { select_deduct('1') }

        @deduct_no_btn = button(
          text: 'لا — بدون خصم',
          text_size: 13.5,
          all_caps: false,
          min_height: UiTheme.dp(self, 48),
          layout: { width: 0, height: :wrap_content, weight: 1.0 }
        )
        UiTheme.apply_font(@deduct_no_btn, self, true)
        UiTheme.bind_click(@deduct_no_btn, self) { select_deduct('0') }
      end
      UiTheme.style_rtl(deduct_row, false)

      save_btn = button(
        text: 'حفظ الإعدادات',
        text_color: UiTheme::WHITE,
        text_size: 16.0,
        all_caps: false,
        min_height: UiTheme.dp(self, 50),
        layout: { width: :match_parent, height: :wrap_content }
      )
      save_btn.setBackground(UiTheme.rounded_drawable(self, UiTheme::GREEN_MAIN, 12))
      UiTheme.apply_font(save_btn, self, true)
      UiTheme.bind_click(save_btn, self) { handle_save }

      @status_view = text_view(
        text: @status_msg.to_s,
        text_color: UiTheme::GREEN_TEXT,
        text_size: 13.5,
        padding: [UiTheme.dp(self, 12), UiTheme.dp(self, 10), UiTheme.dp(self, 12), UiTheme.dp(self, 10)],
        visibility: @status_msg.to_s.empty? ? Java::android.view.View::GONE : Java::android.view.View::VISIBLE,
        layout: { width: :match_parent, height: :wrap_content, margins: [0, UiTheme.dp(self, 12), 0, 0] }
      )
      @status_view.setBackground(UiTheme.rounded_drawable(self, UiTheme::GREEN_BG, 10))
      UiTheme.apply_font(@status_view, self, false)
      UiTheme.style_rtl(@status_view)
    end
    card.setBackground(UiTheme.rounded_drawable(self, UiTheme::CARD_WHITE, 16, UiTheme::CARD_BORDER, 1))
    UiTheme.style_rtl(card, false)
  end

  def build_diagnostics_card
    pad = UiTheme.dp(self, 16)
    card = linear_layout(
      orientation: Java::android.widget.LinearLayout::VERTICAL,
      padding: [pad, pad, pad, pad],
      layout: { width: :match_parent, height: :wrap_content }
    ) do
      lbl = text_view(
        text: 'الصيانة والتشخيص الفني',
        text_color: UiTheme::TEXT_PRIMARY,
        text_size: 15.5,
        layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 4)] }
      )
      UiTheme.apply_font(lbl, self, true)
      UiTheme.style_rtl(lbl)

      desc = text_view(
        text: 'فحص جاهزية محرك Ruby وقاعدة SQLite وأزمنة التشغيل وسجل الأخطاء.',
        text_color: UiTheme::TEXT_SECONDARY,
        text_size: 13.0,
        layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 12)] }
      )
      UiTheme.apply_font(desc, self, false)
      UiTheme.style_rtl(desc)

      diag_btn = button(
        text: 'فتح التشخيص الداخلي',
        text_color: UiTheme::DARK_BLUE,
        text_size: 14.5,
        all_caps: false,
        min_height: UiTheme.dp(self, 48),
        layout: { width: :match_parent, height: :wrap_content }
      )
      diag_btn.setBackground(UiTheme.rounded_drawable(self, UiTheme::SECONDARY_BG, 12, UiTheme::CARD_BORDER, 1))
      UiTheme.apply_font(diag_btn, self, true)
      UiTheme.bind_click(diag_btn, self) { UiTheme.launch_activity(self, Java::ComRubotoAndroid11Test::DiagnosticsActivity) }
    end
    card.setBackground(UiTheme.rounded_drawable(self, UiTheme::CARD_WHITE, 16, UiTheme::CARD_BORDER, 1))
    UiTheme.style_rtl(card, false)
  end

  def section_label(label_text)
    tv = text_view(
      text: label_text,
      text_color: UiTheme::TEXT_PRIMARY,
      text_size: 14.0,
      layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 6)] }
    )
    UiTheme.apply_font(tv, self, true)
    UiTheme.style_rtl(tv)
  end

  def labeled_input(label_text, initial_value, hint_text)
    section_label(label_text)
    field = edit_text(
      text: initial_value.to_s,
      hint: hint_text,
      text_color: UiTheme::TEXT_PRIMARY,
      hint_text_color: UiTheme::TEXT_SECONDARY,
      text_size: 15.5,
      single_line: true,
      gravity: Java::android.view.Gravity::RIGHT | Java::android.view.Gravity::CENTER_VERTICAL,
      padding: [UiTheme.dp(self, 12), UiTheme.dp(self, 10), UiTheme.dp(self, 12), UiTheme.dp(self, 10)],
      min_height: UiTheme.dp(self, 48),
      layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 12)] }
    )
    field.setBackground(UiTheme.rounded_drawable(self, UiTheme::LIGHT_BG, 10, UiTheme::CARD_BORDER, 1))
    UiTheme.apply_font(field, self, false)
    UiTheme.style_rtl(field)
    field
  end

  def select_paper(width)
    @paper_width = width
    refresh_toggles
  end

  def select_deduct(val)
    @deduct_stock = val
    refresh_toggles
  end

  def refresh_toggles
    style_toggle_btn(@paper_58_btn, @paper_width == '58mm')
    style_toggle_btn(@paper_80_btn, @paper_width == '80mm')
    style_toggle_btn(@deduct_yes_btn, @deduct_stock == '1')
    style_toggle_btn(@deduct_no_btn, @deduct_stock == '0')
  end

  def style_toggle_btn(btn, selected)
    return unless btn

    if selected
      btn.setBackground(UiTheme.rounded_drawable(self, UiTheme::PRIMARY_BLUE, 10))
      btn.setTextColor(UiTheme::WHITE)
    else
      btn.setBackground(UiTheme.rounded_drawable(self, UiTheme::ACCENT_BG, 10, UiTheme::CARD_BORDER, 1))
      btn.setTextColor(UiTheme::TEXT_PRIMARY)
    end
  end

  def handle_save
    saved = @db.save_store_settings(
      store_name: @store_input.getText.to_s,
      currency_symbol: @currency_input.getText.to_s,
      printer_paper_width: @paper_width,
      free_invoice_deduct_stock: @deduct_stock
    )
    @status_msg = "تم حفظ الإعدادات بنجاح (#{AppMetrics.format_ms(saved[:elapsed_ms])})."
    @status_view.setText(@status_msg)
    @status_view.setTextColor(UiTheme::GREEN_TEXT)
    @status_view.setBackground(UiTheme.rounded_drawable(self, UiTheme::GREEN_BG, 10))
    @status_view.setVisibility(Java::android.view.View::VISIBLE)
    toast('تم حفظ الإعدادات')
  rescue Exception => e
    AppMetrics.record_error('SettingsActivity.handle_save', e)
    @status_msg = "تعذر الحفظ: #{e.message}"
    @status_view.setText(@status_msg)
    @status_view.setTextColor(UiTheme::RED_TEXT)
    @status_view.setBackground(UiTheme.rounded_drawable(self, UiTheme::RED_BG, 10))
    @status_view.setVisibility(Java::android.view.View::VISIBLE)
    toast(@status_msg)
  end
end
