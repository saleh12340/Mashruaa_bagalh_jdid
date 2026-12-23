require 'ruboto/activity'
require 'ruboto/widget'
require 'ruboto/toast'
require 'app_metrics'
require 'ui_theme'
require 'database_manager'
require 'ruby_runtime_probe'

ruboto_import_widgets :Button, :LinearLayout, :ScrollView, :TextView

class RubotoRubyTestActivity
  FEATURED_SECTION = {
    key: 'invoices',
    title: 'الفواتير',
    subtitle: 'بيع • شراء • فاتورة حرة • سند سريع',
    icon: :ic_sec_invoices,
    icon_bg: UiTheme::PRIMARY_BLUE,
    icon_fg: UiTheme::WHITE
  }.freeze

  GRID_ROWS = [
    [
      {
        key: 'items',
        title: 'الأصناف والمخزون',
        subtitle: 'المواد والأسعار والتنبيهات',
        icon: :ic_sec_items,
        accent_bg: UiTheme::GREEN_BG,
        accent_fg: UiTheme::GREEN_TEXT
      },
      {
        key: 'customers',
        title: 'العملاء',
        subtitle: 'الحسابات والتحصيل والديون',
        icon: :ic_sec_customers,
        accent_bg: UiTheme::SECONDARY_BG,
        accent_fg: UiTheme::PRIMARY_BLUE
      }
    ],
    [
      {
        key: 'suppliers',
        title: 'الموردون',
        subtitle: 'المشتريات وسداد الالتزامات',
        icon: :ic_sec_suppliers,
        accent_bg: UiTheme::AMBER_BG,
        accent_fg: UiTheme::AMBER_TEXT
      },
      {
        key: 'accounts',
        title: 'الحسابات',
        subtitle: 'المصروفات وسندات الصرف',
        icon: :ic_sec_accounts,
        accent_bg: UiTheme::TEAL_BG,
        accent_fg: UiTheme::TEAL_TEXT
      }
    ],
    [
      {
        key: 'reports',
        title: 'التقارير',
        subtitle: 'المبيعات والأرباح والمخزون',
        icon: :ic_sec_reports,
        accent_bg: UiTheme::INDIGO_BG,
        accent_fg: UiTheme::INDIGO_TEXT
      },
      {
        key: 'operations_log',
        title: 'سجل العمليات',
        subtitle: 'تتبع الحركات بالتسلسل',
        icon: :ic_sec_log,
        accent_bg: UiTheme::SLATE_BG,
        accent_fg: UiTheme::SLATE_TEXT
      }
    ],
    [
      {
        key: 'backup',
        title: 'النسخ الاحتياطي',
        subtitle: 'حفظ نسخة واسترجاع آمن',
        icon: :ic_sec_backup,
        accent_bg: UiTheme::RED_BG,
        accent_fg: UiTheme::RED_TEXT
      },
      {
        key: 'settings',
        title: 'الإعدادات',
        subtitle: 'الهوية والعملة والطباعة',
        icon: :ic_sec_settings,
        accent_bg: UiTheme::ACCENT_BG,
        accent_fg: UiTheme::DARK_BLUE
      }
    ]
  ].freeze

  def onCreate(bundle)
    @create_started = AppMetrics.monotonic_ms
    super
    @saved_scroll_y = bundle ? bundle.getInt('scroll_y', 0) : 0
    @animated_once = bundle ? bundle.getBoolean('animated_once', false) : false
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
    out_state.putBoolean('animated_once', @animated_once == true)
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
    integrity = @db.last_integrity || @db.integrity_check
    unless integrity[:ok]
      raise "تعذر التحقق من سلامة قاعدة البيانات (#{integrity[:quick_check]})"
    end

    @store_name = @db.get_setting('store_name', DatabaseManager::DEFAULT_SETTINGS['store_name'])
    @summary = @db.dashboard_summary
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

    summary = @db.dashboard_summary
    @summary = summary
    @invoices_count_view.setText(summary[:invoices].to_s) if @invoices_count_view
    @items_count_view.setText(summary[:items].to_s) if @items_count_view
    @customers_count_view.setText(summary[:customers].to_s) if @customers_count_view
  rescue Exception => e
    AppMetrics.record_error('RubotoRubyTestActivity.refresh_store_header', e)
  end

  def restore_scroll_position
    return unless @scroll_view && @saved_scroll_y.to_i > 0

    y = @saved_scroll_y.to_i
    @scroll_view.post { @scroll_view.scrollTo(0, y) }
  end

  def build_main_ui
    pad_h = UiTheme.dp(self, 16)
    should_animate = !@animated_once

    @scroll_view = scroll_view(
      background_color: UiTheme::LIGHT_BG,
      fill_viewport: true
    ) do
      linear_layout(
        orientation: Java::android.widget.LinearLayout::VERTICAL,
        padding: [pad_h, UiTheme.dp(self, 12), pad_h, UiTheme.dp(self, 22)],
        layout: { width: :match_parent, height: :wrap_content }
      ) do
        header = build_header_card
        featured = build_featured_card(FEATURED_SECTION)
        build_grid_heading
        grid_rows = GRID_ROWS.map { |pair| build_grid_row(pair) }
        footer = build_footer_diagnostics_row

        if should_animate
          UiTheme.animate_enter(header, self, 0, 8, 220)
          UiTheme.animate_enter(featured, self, 35, 10, 220)
          grid_rows.each_with_index do |r, idx|
            UiTheme.animate_enter(r, self, 70 + (idx * 30), 10, 210)
          end
          UiTheme.animate_enter(footer, self, 190, 8, 200)
          @animated_once = true
        end
      end
    end

    @scroll_view.setVerticalScrollBarEnabled(false)
    UiTheme.style_rtl(@scroll_view, false)
    self.content_view = @scroll_view
  end

  def build_header_card
    header = linear_layout(
      orientation: Java::android.widget.LinearLayout::VERTICAL,
      padding: [UiTheme.dp(self, 16), UiTheme.dp(self, 16), UiTheme.dp(self, 16), UiTheme.dp(self, 14)],
      layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 12)] }
    ) do
      top_row = linear_layout(
        orientation: Java::android.widget.LinearLayout::HORIZONTAL,
        gravity: Java::android.view.Gravity::CENTER_VERTICAL,
        layout: { width: :match_parent, height: :wrap_content }
      ) do
        emblem = linear_layout(
          orientation: Java::android.widget.LinearLayout::VERTICAL,
          gravity: Java::android.view.Gravity::CENTER,
          layout: { width: UiTheme.dp(self, 46), height: UiTheme.dp(self, 46) }
        )
        emblem.setBackground(UiTheme.rounded_drawable(self, UiTheme::GLASS_BG, 14, UiTheme::GLASS_BORDER, 1))
        store_icon = UiTheme.tinted_icon(self, :ic_store_mark, UiTheme::WHITE, 24)
        emblem.addView(store_icon) if store_icon
        UiTheme.set_rtl_margins(emblem, self, 0, 0, 12, 0)

        title_col = linear_layout(
          orientation: Java::android.widget.LinearLayout::VERTICAL,
          layout: { width: 0, height: :wrap_content, weight: 1.0 }
        ) do
          @store_title_view = text_view(
            text: @store_name,
            text_color: UiTheme::WHITE,
            text_size: 20.0,
            max_lines: 1,
            ellipsize: Java::android.text.TextUtils::TruncateAt::END,
            layout: { width: :match_parent, height: :wrap_content }
          )
          UiTheme.apply_font(@store_title_view, self, true)
          UiTheme.style_rtl(@store_title_view)

          subtitle_tv = text_view(
            text: 'إدارة المبيعات والمخزون والحسابات',
            text_color: UiTheme::HEADER_SUBTEXT,
            text_size: 12.5,
            max_lines: 1,
            ellipsize: Java::android.text.TextUtils::TruncateAt::END,
            layout: { width: :match_parent, height: :wrap_content, margins: [0, UiTheme.dp(self, 1), 0, 0] }
          )
          UiTheme.apply_font(subtitle_tv, self, false)
          UiTheme.style_rtl(subtitle_tv)
        end
        UiTheme.style_rtl(title_col, false)
      end
      UiTheme.style_rtl(top_row, false)

      divider = linear_layout(
        orientation: Java::android.widget.LinearLayout::HORIZONTAL,
        background_color: 0x33FFFFFF,
        layout: { width: :match_parent, height: [UiTheme.dp(self, 1), 1].max, margins: [0, UiTheme.dp(self, 12), 0, UiTheme.dp(self, 10)] }
      )

      stats_row = linear_layout(
        orientation: Java::android.widget.LinearLayout::HORIZONTAL,
        gravity: Java::android.view.Gravity::CENTER_VERTICAL,
        layout: { width: :match_parent, height: :wrap_content }
      ) do
        @invoices_count_view = build_stat_pill('الفواتير', @summary[:invoices], 6)
        @items_count_view = build_stat_pill('الأصناف', @summary[:items], 6)
        @customers_count_view = build_stat_pill('العملاء', @summary[:customers], 0)
      end
      UiTheme.style_rtl(stats_row, false)
    end

    header.setBackground(UiTheme.gradient_drawable(self, UiTheme::DARK_BLUE, UiTheme::HEADER_END, 20))
    UiTheme.set_elevation(header, self, 3)
    UiTheme.style_rtl(header, false)
    header
  end

  def build_stat_pill(label_text, count_value, end_margin_dp)
    value_tv = nil
    pill = linear_layout(
      orientation: Java::android.widget.LinearLayout::VERTICAL,
      gravity: Java::android.view.Gravity::CENTER,
      padding: [UiTheme.dp(self, 8), UiTheme.dp(self, 6), UiTheme.dp(self, 8), UiTheme.dp(self, 6)],
      layout: { width: 0, height: :wrap_content, weight: 1.0 }
    ) do
      value_tv = text_view(
        text: count_value.to_i.to_s,
        text_color: UiTheme::WHITE,
        text_size: 16.0,
        gravity: Java::android.view.Gravity::CENTER,
        layout: { width: :match_parent, height: :wrap_content }
      )
      UiTheme.apply_font(value_tv, self, true)

      lbl = text_view(
        text: label_text,
        text_color: UiTheme::HEADER_SUBTEXT,
        text_size: 11.5,
        gravity: Java::android.view.Gravity::CENTER,
        layout: { width: :match_parent, height: :wrap_content }
      )
      UiTheme.apply_font(lbl, self, false)
    end
    pill.setBackground(UiTheme.rounded_drawable(self, UiTheme::GLASS_BG, 12))
    UiTheme.set_rtl_margins(pill, self, 0, 0, end_margin_dp, 0) if end_margin_dp > 0
    UiTheme.style_rtl(pill, false)
    value_tv
  end

  def build_featured_card(sec)
    card = linear_layout(
      orientation: Java::android.widget.LinearLayout::HORIZONTAL,
      gravity: Java::android.view.Gravity::CENTER_VERTICAL,
      clickable: true,
      focusable: true,
      minimum_height: UiTheme.dp(self, 74),
      padding: [UiTheme.dp(self, 14), UiTheme.dp(self, 13), UiTheme.dp(self, 14), UiTheme.dp(self, 13)],
      layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 14)] }
    ) do
      icon_box = linear_layout(
        orientation: Java::android.widget.LinearLayout::VERTICAL,
        gravity: Java::android.view.Gravity::CENTER,
        layout: { width: UiTheme.dp(self, 48), height: UiTheme.dp(self, 48) }
      )
      icon_box.setBackground(UiTheme.rounded_drawable(self, sec[:icon_bg], 14))
      icon_iv = UiTheme.tinted_icon(self, sec[:icon], sec[:icon_fg], 24)
      icon_box.addView(icon_iv) if icon_iv
      UiTheme.set_rtl_margins(icon_box, self, 0, 0, 14, 0)

      text_col = linear_layout(
        orientation: Java::android.widget.LinearLayout::VERTICAL,
        layout: { width: 0, height: :wrap_content, weight: 1.0 }
      ) do
        title_tv = text_view(
          text: sec[:title],
          text_color: UiTheme::DARK_BLUE,
          text_size: 18.0,
          max_lines: 1,
          layout: { width: :match_parent, height: :wrap_content }
        )
        UiTheme.apply_font(title_tv, self, true)
        UiTheme.style_rtl(title_tv)

        sub_tv = text_view(
          text: sec[:subtitle],
          text_color: UiTheme::TEXT_SECONDARY,
          text_size: 12.5,
          max_lines: 1,
          ellipsize: Java::android.text.TextUtils::TruncateAt::END,
          layout: { width: :match_parent, height: :wrap_content, margins: [0, UiTheme.dp(self, 1), 0, 0] }
        )
        UiTheme.apply_font(sub_tv, self, false)
        UiTheme.style_rtl(sub_tv)
      end
      UiTheme.set_rtl_margins(text_col, self, 0, 0, 8, 0)
      UiTheme.style_rtl(text_col, false)

      chevron_iv = UiTheme.tinted_icon(self, :ic_chevron_left, UiTheme::PRIMARY_BLUE, 22)
      text_col.getParent.addView(chevron_iv) if chevron_iv
    end

    card.setBackground(UiTheme.ripple_drawable(self, UiTheme::CARD_WHITE, 18, UiTheme::FEATURED_BORDER, 1))
    UiTheme.set_elevation(card, self, 2)
    UiTheme.style_rtl(card, false)
    UiTheme.bind_click(card, self) { open_section(sec[:key]) }
    card
  end

  def build_grid_heading
    heading = text_view(
      text: 'الأقسام الرئيسية',
      text_color: UiTheme::TEXT_SECONDARY,
      text_size: 13.0,
      layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 8)] }
    )
    UiTheme.apply_font(heading, self, true)
    UiTheme.style_rtl(heading)
    heading
  end

  def build_grid_row(pair)
    row = linear_layout(
      orientation: Java::android.widget.LinearLayout::HORIZONTAL,
      layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 10)] }
    ) do
      build_grid_card(pair[0], 10)
      build_grid_card(pair[1], 0)
    end
    UiTheme.style_rtl(row, false)
    row
  end

  def build_grid_card(sec, end_margin_dp)
    card = linear_layout(
      orientation: Java::android.widget.LinearLayout::VERTICAL,
      clickable: true,
      focusable: true,
      minimum_height: UiTheme.dp(self, 102),
      padding: [UiTheme.dp(self, 12), UiTheme.dp(self, 12), UiTheme.dp(self, 12), UiTheme.dp(self, 11)],
      layout: { width: 0, height: :wrap_content, weight: 1.0 }
    ) do
      top_line = linear_layout(
        orientation: Java::android.widget.LinearLayout::HORIZONTAL,
        gravity: Java::android.view.Gravity::CENTER_VERTICAL,
        layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 10)] }
      ) do
        icon_box = linear_layout(
          orientation: Java::android.widget.LinearLayout::VERTICAL,
          gravity: Java::android.view.Gravity::CENTER,
          layout: { width: UiTheme.dp(self, 40), height: UiTheme.dp(self, 40) }
        )
        icon_box.setBackground(UiTheme.rounded_drawable(self, sec[:accent_bg], 12))
        icon_iv = UiTheme.tinted_icon(self, sec[:icon], sec[:accent_fg], 21)
        icon_box.addView(icon_iv) if icon_iv

        spacer = linear_layout(
          orientation: Java::android.widget.LinearLayout::HORIZONTAL,
          layout: { width: 0, height: UiTheme.dp(self, 1), weight: 1.0 }
        )

        chevron_iv = UiTheme.tinted_icon(self, :ic_chevron_left, UiTheme::TEXT_SECONDARY, 16)
        spacer.getParent.addView(chevron_iv) if chevron_iv
      end
      UiTheme.style_rtl(top_line, false)

      title_tv = text_view(
        text: sec[:title],
        text_color: UiTheme::TEXT_PRIMARY,
        text_size: 15.0,
        max_lines: 1,
        ellipsize: Java::android.text.TextUtils::TruncateAt::END,
        layout: { width: :match_parent, height: :wrap_content }
      )
      UiTheme.apply_font(title_tv, self, true)
      UiTheme.style_rtl(title_tv)

      sub_tv = text_view(
        text: sec[:subtitle],
        text_color: UiTheme::TEXT_SECONDARY,
        text_size: 11.5,
        max_lines: 1,
        ellipsize: Java::android.text.TextUtils::TruncateAt::END,
        layout: { width: :match_parent, height: :wrap_content, margins: [0, UiTheme.dp(self, 2), 0, 0] }
      )
      UiTheme.apply_font(sub_tv, self, false)
      UiTheme.style_rtl(sub_tv)
    end

    card.setBackground(UiTheme.ripple_drawable(self, UiTheme::CARD_WHITE, 16, UiTheme::CARD_BORDER, 1))
    UiTheme.set_elevation(card, self, 1)
    UiTheme.set_rtl_margins(card, self, 0, 0, end_margin_dp, 0) if end_margin_dp > 0
    UiTheme.style_rtl(card, false)
    UiTheme.bind_click(card, self) { open_section(sec[:key]) }
    card
  end

  def build_footer_diagnostics_row
    row = linear_layout(
      orientation: Java::android.widget.LinearLayout::HORIZONTAL,
      gravity: Java::android.view.Gravity::CENTER_VERTICAL,
      clickable: true,
      focusable: true,
      minimum_height: UiTheme.dp(self, 50),
      padding: [UiTheme.dp(self, 14), UiTheme.dp(self, 10), UiTheme.dp(self, 14), UiTheme.dp(self, 10)],
      layout: { width: :match_parent, height: :wrap_content, margins: [0, UiTheme.dp(self, 4), 0, 0] }
    ) do
      icon_iv = UiTheme.tinted_icon(self, :ic_diagnostics, UiTheme::SLATE_TEXT, 19)
      if icon_iv
        @view_parent.addView(icon_iv)
        UiTheme.set_rtl_margins(icon_iv, self, 0, 0, 10, 0)
      end

      lbl = text_view(
        text: 'التشخيص الداخلي وفحص النظام',
        text_color: UiTheme::SLATE_TEXT,
        text_size: 13.0,
        max_lines: 1,
        layout: { width: 0, height: :wrap_content, weight: 1.0 }
      )
      UiTheme.apply_font(lbl, self, true)
      UiTheme.style_rtl(lbl)

      chevron_iv = UiTheme.tinted_icon(self, :ic_chevron_left, UiTheme::TEXT_SECONDARY, 18)
      @view_parent.addView(chevron_iv) if chevron_iv
    end
    row.setBackground(UiTheme.ripple_drawable(self, UiTheme::SLATE_BG, 14, UiTheme::CARD_BORDER, 1))
    UiTheme.style_rtl(row, false)
    UiTheme.bind_click(row, self) { open_diagnostics }
    row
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
        retry_btn.setBackground(UiTheme.ripple_drawable(self, UiTheme::PRIMARY_BLUE, 12, nil, 0, 0x33FFFFFF))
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
