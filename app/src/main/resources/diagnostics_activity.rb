require 'ruboto/activity'
require 'ruboto/widget'
require 'ruboto/toast'
require 'app_metrics'
require 'ui_theme'
require 'database_manager'

ruboto_import_widgets :Button, :LinearLayout, :ScrollView, :TextView

class DiagnosticsActivity
  def onCreate(bundle)
    super
    setTitle('التشخيص الداخلي — بقالة العزي')
    @db = DatabaseManager.new(self)
    build_ui
    refresh_diagnostics
  rescue Exception => e
    AppMetrics.record_error('DiagnosticsActivity.onCreate', e)
    UiTheme.render_error_screen(self, 'خطأ في شاشة التشخيص', e)
  end

  def onResume
    super
    refresh_diagnostics if @db && @runtime_view
  end

  def onDestroy
    @db.close if @db
    super
  end

  private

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
        build_header(gap)

        @runtime_view = diagnostic_card('1. حالة محرك Ruby والنظام', gap)
        @sqlite_view = diagnostic_card('2. حالة SQLite وسلامة الجداول', gap)
        @probe_view = diagnostic_card('3. اختبارات التشغيل الحقيقية', gap)
        @errors_view = diagnostic_card('4. آخر عملية ناجحة وآخر خطأ', gap)

        actions_row = linear_layout(
          orientation: Java::android.widget.LinearLayout::VERTICAL,
          layout: { width: :match_parent, height: :wrap_content }
        ) do
          recheck_btn = button(
            text: 'إعادة فحص Ruby و SQLite الآن',
            text_color: UiTheme::WHITE,
            text_size: 15.0,
            all_caps: false,
            min_height: UiTheme.dp(self, 48),
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 10)] }
          )
          recheck_btn.setBackground(UiTheme.rounded_drawable(self, UiTheme::PRIMARY_BLUE, 12))
          UiTheme.apply_font(recheck_btn, self, true)
          UiTheme.bind_click(recheck_btn, self) { handle_recheck }

          legacy_btn = button(
            text: 'عرض السجلات التجريبية السابقة (test_entries)',
            text_color: UiTheme::DARK_BLUE,
            text_size: 14.0,
            all_caps: false,
            min_height: UiTheme.dp(self, 48),
            layout: { width: :match_parent, height: :wrap_content }
          )
          legacy_btn.setBackground(UiTheme.rounded_drawable(self, UiTheme::SECONDARY_BG, 12, UiTheme::CARD_BORDER, 1))
          UiTheme.apply_font(legacy_btn, self, true)
          UiTheme.bind_click(legacy_btn, self) { UiTheme.launch_activity(self, Java::ComRubotoAndroid11Test::SavedRecordsActivity) }
        end
        UiTheme.style_rtl(actions_row, false)
      end
    end

    UiTheme.style_rtl(root, false)
    self.content_view = root
  end

  def build_header(bottom_margin)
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
          text: 'التشخيص الداخلي للنظام',
          text_color: UiTheme::WHITE,
          text_size: 19.0,
          layout: { width: :match_parent, height: :wrap_content }
        )
        UiTheme.apply_font(t, self, true)
        UiTheme.style_rtl(t)

        sub = text_view(
          text: 'شاشة فنية داخلية منفصلة عن واجهة المتجر اليومية',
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

  def diagnostic_card(heading_text, bottom_margin)
    body_tv = nil
    pad = UiTheme.dp(self, 14)
    card = linear_layout(
      orientation: Java::android.widget.LinearLayout::VERTICAL,
      padding: [pad, pad, pad, pad],
      layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, bottom_margin] }
    ) do
      h = text_view(
        text: heading_text,
        text_color: UiTheme::DARK_BLUE,
        text_size: 15.5,
        layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 6)] }
      )
      UiTheme.apply_font(h, self, true)
      UiTheme.style_rtl(h)

      body_tv = text_view(
        text: 'جاري التحميل...',
        text_color: UiTheme::TEXT_PRIMARY,
        text_size: 13.5,
        layout: { width: :match_parent, height: :wrap_content }
      )
      UiTheme.apply_font(body_tv, self, false)
      UiTheme.style_rtl(body_tv)
    end
    card.setBackground(UiTheme.rounded_drawable(self, UiTheme::CARD_WHITE, 14, UiTheme::CARD_BORDER, 1))
    UiTheme.style_rtl(card, false)
    body_tv
  end

  def handle_recheck
    refresh_diagnostics
    AppMetrics.record_success('تم تحديث فحص التشخيص الداخلي')
    toast('اكتمل فحص Ruby و SQLite بنجاح')
  end

  def refresh_diagnostics
    require 'ruby_runtime_probe'
    snap = AppMetrics.snapshot
    integrity = @db.integrity_check
    counts = @db.table_counts
    probe = RubyRuntimeProbe.run_all(db_count: counts['test_entries'])

    runtime_lines = [
      "• حالة JRuby: #{snap[:jruby_ready] ? 'جاهز ويعمل' : 'غير مهيأ'}",
      "• الإصدار: Ruby #{RUBY_VERSION} / #{RUBY_ENGINE} #{RubyRuntimeProbe.jruby_version_string}",
      "• الجهاز والنظام: #{RubyRuntimeProbe.android_environment_summary}",
      "• بدء التطبيق حتى JRuby: #{AppMetrics.format_ms(snap[:app_start_to_jruby_ms])}",
      "• بناء الشاشة الرئيسية: #{AppMetrics.format_ms(snap[:first_screen_ms])}",
      "• تهيئة قاعدة البيانات: #{AppMetrics.format_ms(snap[:db_init_ms])}"
    ]
    @runtime_view.setText(UiTheme.english_digits(runtime_lines.join("\n")))

    sqlite_lines = [
      "• سلامة القاعدة (quick_check): #{integrity[:ok] ? 'سليمة (OK)' : integrity[:quick_check]}",
      "• إصدار المخطط (PRAGMA user_version): #{integrity[:schema_version]}",
      "• المفاتيح الأجنبية (foreign_keys): #{integrity[:foreign_keys_enabled] ? 'مفعلة (ON)' : 'غير مفعلة'}",
      "• زمن فحص القاعدة: #{AppMetrics.format_ms(integrity[:elapsed_ms])}",
      '• عدد الصفوف في الجداول:'
    ]
    counts.each do |tbl, cnt|
      sqlite_lines << "  - #{tbl}: #{cnt}"
    end
    @sqlite_view.setText(UiTheme.english_digits(sqlite_lines.join("\n")))

    probe_lines = ["الناجح: #{probe[:passed]}/#{probe[:total]} (#{AppMetrics.format_ms(probe[:elapsed_ms])})"]
    probe[:checks].each do |c|
      mark = c[:passed] ? '✓' : '✗'
      probe_lines << "#{mark} #{c[:label]}: #{c[:detail]}"
    end
    @probe_view.setText(UiTheme.english_digits(probe_lines.join("\n")))

    err_lines = [
      "• آخر عملية ناجحة: #{snap[:last_success] || 'لا يوجد بعد'}",
      "• آخر خطأ مسجل: #{snap[:last_error] || 'لا توجد أخطاء مسجلة'}"
    ]
    crash_text = read_last_crash_report
    err_lines << "• آخر تقرير نظام (ruboto-startup-error.txt):\n#{crash_text}" if crash_text
    @errors_view.setText(UiTheme.english_digits(err_lines.join("\n")))
  end

  def read_last_crash_report
    file_path = File.join(getFilesDir.getAbsolutePath, 'ruboto-startup-error.txt')
    return nil unless File.exist?(file_path)

    content = File.read(file_path).to_s.strip
    content.empty? ? nil : content.lines.first(8).join.strip
  rescue Exception
    nil
  end
end
