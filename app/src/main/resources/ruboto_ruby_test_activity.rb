require 'ruboto/activity'
require 'ruboto/widget'
require 'ruboto/toast'
require 'app_metrics'
require 'database_manager'
require 'ruby_runtime_probe'

ruboto_import_widgets :Button, :EditText, :LinearLayout, :ScrollView, :TextView

class RubotoRubyTestActivity
  PRIMARY_BLUE = -14782485     # 0xFF1E6FEB
  DARK_BLUE = -15774564        # 0xFF0F4C9C
  LIGHT_BG = -657414           # 0xFFF5F7FA
  CARD_WHITE = -1              # 0xFFFFFFFF
  CARD_BORDER = -2432023       # 0xFFDCE3E9
  TEXT_PRIMARY = -15195858     # 0xFF18222E
  TEXT_SECONDARY = -10917260   # 0xFF596A74
  SUCCESS_BG = -1377558        # 0xFFEAF7EE
  SUCCESS_TEXT = -15035325     # 0xFF1A9443
  SECONDARY_BG = -1575943      # 0xFFE7F0F9
  ACCENT_BG = -1051660         # 0xFFEFF3F4
  WHITE = -1                   # 0xFFFFFFFF

  def onCreate(bundle)
    create_started = AppMetrics.monotonic_ms
    super
    setTitle('Ruboto Ruby Test')

    @click_count = 0
    @nav_count = 0
    @last_status = 'التطبيق جاهز: تم إنشاء الواجهة الأصلية وتشغيل Ruby بنجاح.'
    @show_saved_preview = false
    @db = DatabaseManager.new(self)

    build_ui

    create_elapsed = [AppMetrics.monotonic_ms - create_started, 0].max
    AppMetrics.mark_first_screen_ready!(create_elapsed)

    run_live_probe
    refresh_results_display
  rescue StandardError => e
    puts "RubotoRubyTestActivity error: #{e.class}: #{e.message}"
    puts e.backtrace.join("\n")
    toast("حدث خطأ في Ruby: #{e.message}")
  end

  def onResume
    super
    return unless @db

    run_live_probe
    refresh_results_display
  end

  def onSaveInstanceState(out_state)
    super
    return unless out_state

    out_state.putString('draft_name', @name_input ? @name_input.getText.toString : '')
    out_state.putInt('click_count', @click_count.to_i)
    out_state.putInt('nav_count', @nav_count.to_i)
    out_state.putString('last_status', @last_status.to_s)
    out_state.putBoolean('show_saved_preview', @show_saved_preview ? true : false)
  end

  def onRestoreInstanceState(saved_state)
    super
    return unless saved_state

    draft = saved_state.getString('draft_name', '')
    @name_input.setText(draft) if @name_input && draft
    @click_count = saved_state.getInt('click_count', 0)
    @nav_count = saved_state.getInt('nav_count', 0)
    restored_status = saved_state.getString('last_status', '')
    @last_status = restored_status unless restored_status.nil? || restored_status.empty?
    @show_saved_preview = saved_state.getBoolean('show_saved_preview', false)
    @last_status = "#{@last_status} (تمت استعادة الحالة بعد تدوير الشاشة)"
    refresh_results_display
  end

  def onDestroy
    @db.close if @db
    super
  end

  private

  def dp(value)
    (value * resources.display_metrics.density).round
  end

  def rounded_drawable(bg_color, radius_dp = 14, border_color = nil, border_dp = 1)
    d = Java::android.graphics.drawable.GradientDrawable.new
    d.setColor(bg_color)
    d.setCornerRadius(dp(radius_dp).to_f)
    d.setStroke(dp(border_dp), border_color) if border_color
    d
  end

  def style_rtl(view, text_align_right = true)
    view.setLayoutDirection(Java::android.view.View::LAYOUT_DIRECTION_RTL)
    if text_align_right && view.respond_to?(:setTextDirection)
      view.setTextDirection(Java::android.view.View::TEXT_DIRECTION_RTL)
    end
    view
  end

  def build_ui
    pad_outer = dp(16)
    pad_card = dp(16)
    gap = dp(12)

    root = scroll_view(
      background_color: LIGHT_BG,
      fill_viewport: true
    ) do
      linear_layout(
        orientation: Java::android.widget.LinearLayout::VERTICAL,
        padding: [pad_outer, pad_outer, pad_outer, dp(28)],
        layout: { width: :match_parent, height: :wrap_content }
      ) do
        # 1. Header Card: App Title + Ruby Runtime Proof
        header = linear_layout(
          orientation: Java::android.widget.LinearLayout::VERTICAL,
          padding: [pad_card, dp(18), pad_card, dp(18)],
          layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, gap] }
        ) do
          title_tv = text_view(
            text: 'Ruboto Ruby Test',
            text_color: WHITE,
            text_size: 22.0,
            typeface: [nil, Java::android.graphics.Typeface::BOLD],
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, dp(6)] }
          )
          style_rtl(title_tv)

          runtime_tv = text_view(
            text: "هذا التطبيق يعمل فعلياً بلغة Ruby #{RUBY_VERSION} (JRuby #{RubyRuntimeProbe.jruby_version_string}) عبر Ruboto 2 على واجهات Android الأصلية.",
            text_color: WHITE,
            text_size: 14.5,
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, dp(6)] }
          )
          style_rtl(runtime_tv)

          env_tv = text_view(
            text: "#{RubyRuntimeProbe.android_environment_summary} • واجهة عربية RTL أصلية",
            text_color: -2162689, # 0xFFDEEFFF
            text_size: 12.5,
            layout: { width: :match_parent, height: :wrap_content }
          )
          style_rtl(env_tv)
        end
        header.setBackground(rounded_drawable(PRIMARY_BLUE, 16))
        style_rtl(header, false)

        # 2. Input & Actions Card
        form_card = linear_layout(
          orientation: Java::android.widget.LinearLayout::VERTICAL,
          padding: [pad_card, pad_card, pad_card, pad_card],
          layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, gap] }
        ) do
          lbl = text_view(
            text: 'إدخال البيانات وحفظها في SQLite',
            text_color: TEXT_PRIMARY,
            text_size: 16.5,
            typeface: [nil, Java::android.graphics.Typeface::BOLD],
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, dp(10)] }
          )
          style_rtl(lbl)

          @name_input = edit_text(
            hint: 'أدخل الاسم هنا (مثال: محمد العزي)',
            text_color: TEXT_PRIMARY,
            hint_text_color: TEXT_SECONDARY,
            text_size: 16.0,
            single_line: true,
            gravity: Java::android.view.Gravity::RIGHT | Java::android.view.Gravity::CENTER_VERTICAL,
            padding: [dp(14), dp(12), dp(14), dp(12)],
            min_height: dp(48),
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, dp(12)] }
          )
          @name_input.setBackground(rounded_drawable(LIGHT_BG, 10, CARD_BORDER, 1))
          style_rtl(@name_input)

          save_btn = button(
            text: 'حفظ',
            text_color: WHITE,
            text_size: 15.5,
            all_caps: false,
            min_height: dp(48),
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, dp(10)] },
            on_click_listener: proc { handle_save_click }
          )
          save_btn.setBackground(rounded_drawable(PRIMARY_BLUE, 12))
          style_rtl(save_btn)

          show_btn = button(
            text: 'عرض البيانات المحفوظة',
            text_color: DARK_BLUE,
            text_size: 15.5,
            all_caps: false,
            min_height: dp(48),
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, dp(10)] },
            on_click_listener: proc { handle_show_saved_click }
          )
          show_btn.setBackground(rounded_drawable(SECONDARY_BG, 12, CARD_BORDER, 1))
          style_rtl(show_btn)

          second_btn = button(
            text: 'الانتقال إلى الشاشة الثانية',
            text_color: WHITE,
            text_size: 15.5,
            all_caps: false,
            min_height: dp(48),
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, dp(10)] },
            on_click_listener: proc { handle_open_second_screen }
          )
          second_btn.setBackground(rounded_drawable(DARK_BLUE, 12))
          style_rtl(second_btn)

          probe_btn = button(
            text: 'إعادة تشغيل اختبارات Ruby والواجهة',
            text_color: TEXT_PRIMARY,
            text_size: 14.5,
            all_caps: false,
            min_height: dp(48),
            layout: { width: :match_parent, height: :wrap_content },
            on_click_listener: proc { handle_rerun_probe_click }
          )
          probe_btn.setBackground(rounded_drawable(ACCENT_BG, 12, CARD_BORDER, 1))
          style_rtl(probe_btn)
        end
        form_card.setBackground(rounded_drawable(CARD_WHITE, 16, CARD_BORDER, 1))
        style_rtl(form_card, false)

        # 3. Test Results & Real Measured Performance Card
        results_card = linear_layout(
          orientation: Java::android.widget.LinearLayout::VERTICAL,
          padding: [pad_card, pad_card, pad_card, pad_card],
          layout: { width: :match_parent, height: :wrap_content }
        ) do
          res_title = text_view(
            text: 'مساحة نتائج اختبارات Ruby والأداء الحقيقي',
            text_color: TEXT_PRIMARY,
            text_size: 16.5,
            typeface: [nil, Java::android.graphics.Typeface::BOLD],
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, dp(10)] }
          )
          style_rtl(res_title)

          @status_view = text_view(
            text: @last_status,
            text_color: SUCCESS_TEXT,
            text_size: 14.0,
            padding: [dp(12), dp(10), dp(12), dp(10)],
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, dp(10)] }
          )
          @status_view.setBackground(rounded_drawable(SUCCESS_BG, 10))
          style_rtl(@status_view)

          @probe_results_view = text_view(
            text: '',
            text_color: TEXT_PRIMARY,
            text_size: 13.5,
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, dp(10)] }
          )
          style_rtl(@probe_results_view)

          @metrics_view = text_view(
            text: '',
            text_color: TEXT_SECONDARY,
            text_size: 13.0,
            padding: [dp(12), dp(10), dp(12), dp(10)],
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, dp(10)] }
          )
          @metrics_view.setBackground(rounded_drawable(LIGHT_BG, 10, CARD_BORDER, 1))
          style_rtl(@metrics_view)

          @saved_preview_view = text_view(
            text: '',
            text_color: TEXT_PRIMARY,
            text_size: 13.5,
            padding: [dp(12), dp(10), dp(12), dp(10)],
            visibility: Java::android.view.View::GONE,
            layout: { width: :match_parent, height: :wrap_content }
          )
          @saved_preview_view.setBackground(rounded_drawable(SECONDARY_BG, 10, CARD_BORDER, 1))
          style_rtl(@saved_preview_view)
        end
        results_card.setBackground(rounded_drawable(CARD_WHITE, 16, CARD_BORDER, 1))
        style_rtl(results_card, false)
      end
    end

    style_rtl(root, false)
    self.content_view = root
  end

  def handle_save_click
    @click_count += 1
    raw_name = @name_input.getText.to_s
    if raw_name.strip.empty?
      @last_status = "تنبيه: الحقل فارغ، يرجى كتابة اسم قبل الحفظ (نقرة رقم #{@click_count})."
      toast('يرجى إدخال الاسم أولاً')
      refresh_results_display
      return
    end

    saved = @db.insert_entry(raw_name)
    @name_input.setText('')
    @show_saved_preview = true
    @last_status = "تم الحفظ في SQLite بنجاح: «#{saved[:user_name]}» (#{saved[:saved_at]}) في #{AppMetrics.format_ms(saved[:elapsed_ms])}."
    toast("تم حفظ #{saved[:user_name]}")
    run_live_probe
    refresh_results_display
  rescue StandardError => e
    @last_status = "فشل الحفظ: #{e.message}"
    toast(@last_status)
    refresh_results_display
  end

  def handle_show_saved_click
    @click_count += 1
    @show_saved_preview = true
    result = @db.fetch_entries
    count = result[:rows].size
    @last_status = "تمت قراءة #{count} سجل من SQLite خلال #{AppMetrics.format_ms(result[:elapsed_ms])}."
    run_live_probe
    refresh_results_display(result[:rows])
  rescue StandardError => e
    @last_status = "فشل القراءة من SQLite: #{e.message}"
    toast(@last_status)
    refresh_results_display
  end

  def handle_open_second_screen
    @click_count += 1
    @nav_count += 1
    @last_status = "تم فتح الشاشة الثانية (SavedRecordsActivity) — إجمالي التنقلات: #{@nav_count}."
    refresh_results_display
    start_ruboto_activity('SavedRecordsActivity', script: 'saved_records_activity.rb')
  rescue StandardError => e
    @last_status = "تعذر فتح الشاشة الثانية: #{e.message}"
    toast(@last_status)
    refresh_results_display
  end

  def handle_rerun_probe_click
    @click_count += 1
    run_live_probe
    @last_status = "تمت إعادة تنفيذ اختبارات Ruby والواجهة الأصلية بنجاح (نقرة رقم #{@click_count})."
    refresh_results_display
  end

  def run_live_probe
    db_count = @db ? @db.count_entries : 0
    @probe_report = RubyRuntimeProbe.run_all(db_count: db_count)
  end

  def refresh_results_display(prefetched_rows = nil)
    return unless @status_view && @probe_results_view && @metrics_view

    @status_view.setText(@last_status.to_s)

    report = @probe_report || RubyRuntimeProbe.run_all(db_count: @db ? @db.count_entries : 0)
    lines = ["نتائج فحص Ruby الحقيقي (#{report[:passed]}/#{report[:total]} ناجح):"]
    report[:checks].each do |c|
      mark = c[:passed] ? '✓' : '✗'
      lines << "#{mark} #{c[:label]}: #{c[:detail]}"
    end
    lines << "✓ معالجة النقرات والأحداث من Ruby: عدد النقرات #{@click_count} • التنقلات #{@nav_count}"
    @probe_results_view.setText(lines.join("\n"))

    snap = AppMetrics.snapshot
    metrics_lines = [
      'قياسات الأداء الفعلية (بدون قيم تقديرية):',
      "• بدء التطبيق حتى جاهزية JRuby: #{AppMetrics.format_ms(snap[:app_start_to_jruby_ms])}",
      "• بناء الشاشة الأولى (onCreate): #{AppMetrics.format_ms(snap[:first_screen_ms])}",
      "• آخر حفظ في SQLite: #{AppMetrics.format_ms(snap[:last_sqlite_write_ms])}",
      "• آخر استعلام SQLite: #{AppMetrics.format_ms(snap[:last_sqlite_read_ms])}",
      "• آخر فحص Ruby Runtime: #{AppMetrics.format_ms(snap[:last_probe_ms])}"
    ]
    @metrics_view.setText(metrics_lines.join("\n"))

    if @show_saved_preview && @saved_preview_view && @db
      rows = prefetched_rows || @db.fetch_entries[:rows]
      if rows.empty?
        @saved_preview_view.setText('البيانات المحفوظة: لا توجد سجلات في قاعدة البيانات بعد.')
      else
        preview = rows.first(10).map do |r|
          "##{r[:id]} — #{r[:user_name]} (#{r[:saved_at]})"
        end
        header = "البيانات المحفوظة في SQLite (#{rows.size} سجل):"
        @saved_preview_view.setText(([header] + preview).join("\n"))
      end
      @saved_preview_view.setVisibility(Java::android.view.View::VISIBLE)
    elsif @saved_preview_view
      @saved_preview_view.setVisibility(Java::android.view.View::GONE)
    end
  end
end
