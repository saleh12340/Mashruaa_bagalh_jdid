require 'ruboto/activity'
require 'ruboto/widget'
require 'ruboto/toast'
require 'app_metrics'
require 'ui_theme'
require 'database_manager'
require 'ruby_runtime_probe'

ruboto_import_widgets :Button, :LinearLayout, :ScrollView, :TextView

class RubotoRubyTestActivity
  SECTIONS = [
    {
      key: 'invoices',
      title: 'الفواتير',
      subtitle: 'فواتير البيع والشراء والفاتورة الحرة والسند السريع',
      badge: 'بيع',
      accent_bg: UiTheme::SECONDARY_BG,
      accent_fg: UiTheme::PRIMARY_BLUE,
      featured: true
    },
    {
      key: 'items',
      title: 'الأصناف والمخزون',
      subtitle: 'إدارة المواد الغذائية والأسعار والوحدات وتنبيهات النقص',
      badge: 'مخزن',
      accent_bg: UiTheme::GREEN_BG,
      accent_fg: UiTheme::GREEN_MAIN,
      featured: false
    },
    {
      key: 'customers',
      title: 'العملاء',
      subtitle: 'سجل العملاء وكشوفات الحساب والتحصيل وحد الائتمان',
      badge: 'عملاء',
      accent_bg: UiTheme::SECONDARY_BG,
      accent_fg: UiTheme::DARK_BLUE,
      featured: false
    },
    {
      key: 'suppliers',
      title: 'الموردون',
      subtitle: 'سجل الموردين وفواتير المشتريات وسداد الالتزامات',
      badge: 'مورد',
      accent_bg: UiTheme::AMBER_BG,
      accent_fg: UiTheme::AMBER_TEXT,
      featured: false
    },
    {
      key: 'accounts',
      title: 'الحسابات',
      subtitle: 'القيود المالية اليومية والمصروفات وسندات القبض والصرف',
      badge: 'مالية',
      accent_bg: UiTheme::GREEN_BG,
      accent_fg: UiTheme::GREEN_TEXT,
      featured: false
    },
    {
      key: 'reports',
      title: 'التقارير',
      subtitle: 'تقارير المبيعات والمشتريات والأرباح والديون وحركة المخزون',
      badge: 'تقارير',
      accent_bg: UiTheme::SECONDARY_BG,
      accent_fg: UiTheme::PRIMARY_BLUE,
      featured: false
    },
    {
      key: 'operations_log',
      title: 'سجل العمليات',
      subtitle: 'تتبع كافة الحركات المحاسبية والمخزنية بالتسلسل الزمني',
      badge: 'سجل',
      accent_bg: UiTheme::ACCENT_BG,
      accent_fg: UiTheme::TEXT_PRIMARY,
      featured: false
    },
    {
      key: 'backup',
      title: 'النسخ الاحتياطي',
      subtitle: 'حفظ نسخة محلية والتحقق من سلامتها واسترجاع البيانات',
      badge: 'نسخ',
      accent_bg: UiTheme::RED_BG,
      accent_fg: UiTheme::RED_MAIN,
      featured: false
    },
    {
      key: 'settings',
      title: 'الإعدادات',
      subtitle: 'اسم البقالة والعملة وعرض ورق الطباعة وخيارات المخزون',
      badge: 'إعداد',
      accent_bg: UiTheme::ACCENT_BG,
      accent_fg: UiTheme::DARK_BLUE,
      featured: false
    }
  ].freeze

  def onCreate(bundle)
    @create_started = AppMetrics.monotonic_ms
    super
    @saved_scroll_y = bundle ? bundle.getInt('scroll_y', 0) : 0
    initialize_app_and_render
  rescue Exception => e
    AppMetrics.record_error('RubotoRubyTestActivity.onCreate', e)
    render_startup_error("#{e.class}: #{e.message}")
  end

  def onResume
    super
    refresh_store_header if @db && @store_title_view
  end

  def onSaveInstanceState(out_state)
    super
    return unless out_state

    scroll_y = @scroll_view ? @scroll_view.getScrollY : @saved_scroll_y.to_i
    out_state.putInt('scroll_y', scroll_y)
  end

  def onRestoreInstanceState(saved_state)
    super
    return unless saved_state

    @saved_scroll_y = saved_state.getInt('scroll_y', 0)
    restore_scroll_position
  end

  def onDestroy
    @db.close if @db
    super
  end

  private

  def initialize_app_and_render
    @db.close if @db
    @db = DatabaseManager.new(self)
    integrity = @db.integrity_check
    unless integrity[:ok]
      raise "تعذر التحقق من سلامة قاعدة البيانات (#{integrity[:quick_check]})"
    end

    @store_name = @db.get_setting('store_name', DatabaseManager::DEFAULT_SETTINGS['store_name'])
    setTitle(@store_name)
    build_main_ui
    restore_scroll_position

    elapsed = [AppMetrics.monotonic_ms - @create_started, 0].max
    AppMetrics.mark_first_screen_ready!(elapsed)
    AppMetrics.record_success('تم فتح الشاشة الرئيسية لبقالة العزي بنجاح')
  end

  def refresh_store_header
    @store_name = @db.get_setting('store_name', DatabaseManager::DEFAULT_SETTINGS['store_name'])
    setTitle(@store_name)
    @store_title_view.setText(@store_name) if @store_title_view
  rescue Exception => e
    AppMetrics.record_error('RubotoRubyTestActivity.refresh_store_header', e)
  end

  def restore_scroll_position
    return unless @scroll_view && @saved_scroll_y.to_i > 0

    y = @saved_scroll_y.to_i
    @scroll_view.post { @scroll_view.scrollTo(0, y) }
  end

  def build_main_ui
    pad_outer = UiTheme.dp(self, 16)
    gap = UiTheme.dp(self, 10)

    @scroll_view = scroll_view(
      background_color: UiTheme::LIGHT_BG,
      fill_viewport: true
    ) do
      linear_layout(
        orientation: Java::android.widget.LinearLayout::VERTICAL,
        padding: [pad_outer, UiTheme.dp(self, 14), pad_outer, UiTheme.dp(self, 24)],
        layout: { width: :match_parent, height: :wrap_content }
      ) do
        build_header_card(gap)
        build_sections_list
        build_footer_diagnostics_row
      end
    end

    UiTheme.style_rtl(@scroll_view, false)
    self.content_view = @scroll_view
  end

  def build_header_card(bottom_margin)
    pad_h = UiTheme.dp(self, 16)
    pad_v = UiTheme.dp(self, 16)

    header = linear_layout(
      orientation: Java::android.widget.LinearLayout::VERTICAL,
      padding: [pad_h, pad_v, pad_h, pad_v],
      layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, bottom_margin] }
    ) do
      top_row = linear_layout(
        orientation: Java::android.widget.LinearLayout::HORIZONTAL,
        gravity: Java::android.view.Gravity::CENTER_VERTICAL,
        layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 6)] }
      ) do
        emblem = text_view(
          text: 'العزي',
          text_color: UiTheme::WHITE,
          text_size: 13.5,
          gravity: Java::android.view.Gravity::CENTER,
          padding: [UiTheme.dp(self, 10), UiTheme.dp(self, 6), UiTheme.dp(self, 10), UiTheme.dp(self, 6)],
          layout: { width: :wrap_content, height: :wrap_content, margins: [0, 0, UiTheme.dp(self, 10), 0] }
        )
        emblem.setBackground(UiTheme.rounded_drawable(self, UiTheme::PRIMARY_BLUE, 10, UiTheme::HEADER_SUBTEXT, 1))
        UiTheme.apply_font(emblem, self, true)

        @store_title_view = text_view(
          text: @store_name,
          text_color: UiTheme::WHITE,
          text_size: 21.0,
          layout: { width: 0, height: :wrap_content, weight: 1.0 }
        )
        UiTheme.apply_font(@store_title_view, self, true)
        UiTheme.style_rtl(@store_title_view)
      end
      UiTheme.style_rtl(top_row, false)

      subtitle_tv = text_view(
        text: 'النظام التجاري والمحاسبي لإدارة المبيعات والمخزون والعملاء والموردين',
        text_color: UiTheme::HEADER_SUBTEXT,
        text_size: 13.5,
        layout: { width: :match_parent, height: :wrap_content }
      )
      UiTheme.apply_font(subtitle_tv, self, false)
      UiTheme.style_rtl(subtitle_tv)
    end
    header.setBackground(UiTheme.rounded_drawable(self, UiTheme::DARK_BLUE, 16))
    UiTheme.style_rtl(header, false)
  end

  def build_sections_list
    section_heading = text_view(
      text: 'أقسام النظام',
      text_color: UiTheme::TEXT_SECONDARY,
      text_size: 13.5,
      layout: { width: :match_parent, height: :wrap_content, margins: [0, UiTheme.dp(self, 4), 0, UiTheme.dp(self, 8)] }
    )
    UiTheme.apply_font(section_heading, self, true)
    UiTheme.style_rtl(section_heading)

    SECTIONS.each do |sec|
      build_section_row(sec)
    end
  end

  def build_section_row(sec)
    row = linear_layout(
      orientation: Java::android.widget.LinearLayout::HORIZONTAL,
      gravity: Java::android.view.Gravity::CENTER_VERTICAL,
      clickable: true,
      focusable: true,
      minimum_height: UiTheme.dp(self, 62),
      padding: [UiTheme.dp(self, 12), UiTheme.dp(self, 10), UiTheme.dp(self, 12), UiTheme.dp(self, 10)],
      layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 8)] }
    ) do
      badge_tv = text_view(
        text: sec[:badge],
        text_color: sec[:accent_fg],
        text_size: 12.0,
        gravity: Java::android.view.Gravity::CENTER,
        min_width: UiTheme.dp(self, 52),
        min_height: UiTheme.dp(self, 38),
        padding: [UiTheme.dp(self, 6), UiTheme.dp(self, 6), UiTheme.dp(self, 6), UiTheme.dp(self, 6)],
        layout: { width: :wrap_content, height: :wrap_content, margins: [0, 0, UiTheme.dp(self, 12), 0] }
      )
      badge_tv.setBackground(UiTheme.rounded_drawable(self, sec[:accent_bg], 10))
      UiTheme.apply_font(badge_tv, self, true)

      text_col = linear_layout(
        orientation: Java::android.widget.LinearLayout::VERTICAL,
        layout: { width: 0, height: :wrap_content, weight: 1.0, margins: [0, 0, UiTheme.dp(self, 8), 0] }
      ) do
        title_tv = text_view(
          text: sec[:title],
          text_color: sec[:featured] ? UiTheme::DARK_BLUE : UiTheme::TEXT_PRIMARY,
          text_size: 16.5,
          layout: { width: :match_parent, height: :wrap_content }
        )
        UiTheme.apply_font(title_tv, self, true)
        UiTheme.style_rtl(title_tv)

        sub_tv = text_view(
          text: sec[:subtitle],
          text_color: UiTheme::TEXT_SECONDARY,
          text_size: 12.5,
          layout: { width: :match_parent, height: :wrap_content }
        )
        UiTheme.apply_font(sub_tv, self, false)
        UiTheme.style_rtl(sub_tv)
      end
      UiTheme.style_rtl(text_col, false)

      chevron_tv = text_view(
        text: '‹',
        text_color: sec[:featured] ? UiTheme::PRIMARY_BLUE : UiTheme::TEXT_SECONDARY,
        text_size: 22.0,
        gravity: Java::android.view.Gravity::CENTER,
        min_width: UiTheme.dp(self, 24),
        layout: { width: :wrap_content, height: :wrap_content }
      )
      UiTheme.apply_font(chevron_tv, self, true)
    end

    bg_color = sec[:featured] ? UiTheme::SECONDARY_BG : UiTheme::CARD_WHITE
    border_color = sec[:featured] ? UiTheme::PRIMARY_BLUE : UiTheme::CARD_BORDER
    row.setBackground(UiTheme.rounded_drawable(self, bg_color, 14, border_color, 1))
    UiTheme.style_rtl(row, false)
    UiTheme.bind_click(row, self) { open_section(sec[:key]) }
  end

  def build_footer_diagnostics_row
    diag_btn = button(
      text: 'التشخيص الداخلي وفحص النظام (Ruby / SQLite)',
      text_color: UiTheme::TEXT_SECONDARY,
      text_size: 13.0,
      all_caps: false,
      min_height: UiTheme.dp(self, 48),
      layout: { width: :match_parent, height: :wrap_content, margins: [0, UiTheme.dp(self, 8), 0, 0] }
    )
    diag_btn.setBackground(UiTheme.rounded_drawable(self, UiTheme::ACCENT_BG, 12, UiTheme::CARD_BORDER, 1))
    UiTheme.apply_font(diag_btn, self, false)
    UiTheme.style_rtl(diag_btn)
    UiTheme.bind_click(diag_btn, self) { open_diagnostics }
  end

  def open_section(section_key)
    if section_key == 'settings'
      UiTheme.launch_activity(self, Java::ComRubotoAndroid11Test::SettingsActivity)
    else
      UiTheme.launch_activity(
        self,
        Java::ComRubotoAndroid11Test::SectionStatusActivity,
        { 'section_key' => section_key.to_s }
      )
    end
  rescue Exception => e
    AppMetrics.record_error("RubotoRubyTestActivity.open_section(#{section_key})", e)
    UiTheme.show_error_dialog(self, 'تعذر فتح القسم', e)
  end

  def open_diagnostics
    UiTheme.launch_activity(self, Java::ComRubotoAndroid11Test::DiagnosticsActivity)
  rescue Exception => e
    AppMetrics.record_error('RubotoRubyTestActivity.open_diagnostics', e)
    UiTheme.show_error_dialog(self, 'تعذر فتح التشخيص الداخلي', e)
  end

  def render_startup_error(message)
    pad = UiTheme.dp(self, 20)
    root = linear_layout(
      orientation: Java::android.widget.LinearLayout::VERTICAL,
      background_color: UiTheme::LIGHT_BG,
      gravity: Java::android.view.Gravity::CENTER,
      padding: [pad, pad, pad, pad]
    ) do
      card = linear_layout(
        orientation: Java::android.widget.LinearLayout::VERTICAL,
        padding: [pad, pad, pad, pad],
        layout: { width: :match_parent, height: :wrap_content }
      ) do
        title_tv = text_view(
          text: 'تعذر تهيئة النظام',
          text_color: UiTheme::RED_TEXT,
          text_size: 19.0,
          layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 8)] }
        )
        UiTheme.apply_font(title_tv, self, true)
        UiTheme.style_rtl(title_tv)

        msg_tv = text_view(
          text: "السبب: #{message}",
          text_color: UiTheme::TEXT_PRIMARY,
          text_size: 14.5,
          layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 16)] }
        )
        UiTheme.apply_font(msg_tv, self, false)
        UiTheme.style_rtl(msg_tv)

        retry_btn = button(
          text: 'إعادة المحاولة',
          text_color: UiTheme::WHITE,
          text_size: 15.0,
          all_caps: false,
          min_height: UiTheme.dp(self, 48),
          layout: { width: :match_parent, height: :wrap_content }
        )
        retry_btn.setBackground(UiTheme.rounded_drawable(self, UiTheme::PRIMARY_BLUE, 12))
        UiTheme.apply_font(retry_btn, self, true)
        UiTheme.style_rtl(retry_btn)
        UiTheme.bind_click(retry_btn, self) { retry_startup }
      end
      card.setBackground(UiTheme.rounded_drawable(self, UiTheme::CARD_WHITE, 16, UiTheme::RED_MAIN, 1))
      UiTheme.style_rtl(card, false)
    end
    UiTheme.style_rtl(root, false)
    self.content_view = root
  end

  def retry_startup
    initialize_app_and_render
  rescue Exception => e
    AppMetrics.record_error('RubotoRubyTestActivity.retry_startup', e)
    render_startup_error("#{e.class}: #{e.message}")
  end
end
