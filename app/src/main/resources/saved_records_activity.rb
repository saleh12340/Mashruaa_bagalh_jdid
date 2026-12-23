require 'ruboto/activity'
require 'ruboto/widget'
require 'ruboto/toast'
require 'app_metrics'
require 'ui_theme'
require 'database_manager'
require 'ruby_runtime_probe'

ruboto_import_widgets :Button, :LinearLayout, :ListView, :TextView

class SavedRecordsActivity
  PRIMARY_BLUE = -14782485     # 0xFF1E6FEB
  DARK_BLUE = -15774564        # 0xFF0F4C9C
  LIGHT_BG = -657414           # 0xFFF5F7FA
  CARD_WHITE = -1              # 0xFFFFFFFF
  CARD_BORDER = -2432023       # 0xFFDCE3E9
  TEXT_PRIMARY = -15195858     # 0xFF18222E
  TEXT_SECONDARY = -10917260   # 0xFF596A74
  DANGER_FILL = -70420         # 0xFFFDECEC
  DANGER_TEXT = -4510150       # 0xFFBB2E3A
  SECONDARY_BG = -1575943      # 0xFFE7F0F9
  WHITE = -1                   # 0xFFFFFFFF

  def onCreate(bundle)
    super
    setTitle('السجلات المحفوظة — الشاشة الثانية')

    @refresh_count = 0
    @db = DatabaseManager.new(self)
    build_ui
    load_records
  rescue Exception => e
    AppMetrics.record_error('SavedRecordsActivity.onCreate', e)
    UiTheme.render_error_screen(self, 'خطأ في السجلات المحفوظة', e)
  end

  def onResume
    super
    load_records if @db && @records_list
  end

  def onSaveInstanceState(out_state)
    super
    out_state.putInt('refresh_count', @refresh_count.to_i) if out_state
  end

  def onRestoreInstanceState(saved_state)
    super
    return unless saved_state

    @refresh_count = saved_state.getInt('refresh_count', 0)
    load_records if @db && @records_list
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
    pad = dp(16)
    gap = dp(12)

    root = linear_layout(
      orientation: Java::android.widget.LinearLayout::VERTICAL,
      background_color: LIGHT_BG,
      padding: [pad, pad, pad, pad]
    ) do
      header = linear_layout(
        orientation: Java::android.widget.LinearLayout::VERTICAL,
        padding: [pad, pad, pad, pad],
        layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, gap] }
      ) do
        title_tv = text_view(
          text: 'الشاشة الثانية — البيانات المحفوظة',
          text_color: WHITE,
          text_size: 20.0,
          typeface: [nil, Java::android.graphics.Typeface::BOLD],
          layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, dp(4)] }
        )
        style_rtl(title_tv)

        @summary_view = text_view(
          text: 'جاري القراءة من SQLite بواسطة Ruby...',
          text_color: WHITE,
          text_size: 13.5,
          layout: { width: :match_parent, height: :wrap_content }
        )
        style_rtl(@summary_view)
      end
      header.setBackground(rounded_drawable(DARK_BLUE, 16))
      style_rtl(header, false)

      actions_row = linear_layout(
        orientation: Java::android.widget.LinearLayout::HORIZONTAL,
        layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, gap] }
      ) do
        back_btn = button(
          text: 'العودة للرئيسية',
          text_color: WHITE,
          text_size: 14.0,
          all_caps: false,
          min_height: dp(48),
          layout: { width: 0, height: :wrap_content, weight: 1.0, margins: [0, 0, dp(6), 0] }
        )
        back_btn.setBackground(rounded_drawable(PRIMARY_BLUE, 12))
        style_rtl(back_btn)
        UiTheme.bind_click(back_btn, self) { finish }

        refresh_btn = button(
          text: 'تحديث',
          text_color: DARK_BLUE,
          text_size: 14.0,
          all_caps: false,
          min_height: dp(48),
          layout: { width: 0, height: :wrap_content, weight: 0.8, margins: [0, 0, dp(6), 0] }
        )
        refresh_btn.setBackground(rounded_drawable(SECONDARY_BG, 12, CARD_BORDER, 1))
        style_rtl(refresh_btn)
        UiTheme.bind_click(refresh_btn, self) { handle_refresh }

        clear_btn = button(
          text: 'مسح الكل',
          text_color: DANGER_TEXT,
          text_size: 14.0,
          all_caps: false,
          min_height: dp(48),
          layout: { width: 0, height: :wrap_content, weight: 0.8 }
        )
        clear_btn.setBackground(rounded_drawable(DANGER_FILL, 12, CARD_BORDER, 1))
        style_rtl(clear_btn)
        UiTheme.bind_click(clear_btn, self) { confirm_clear_records }
      end
      style_rtl(actions_row, false)

      list_card = linear_layout(
        orientation: Java::android.widget.LinearLayout::VERTICAL,
        padding: [dp(10), dp(10), dp(10), dp(10)],
        layout: { width: :match_parent, height: 0, weight: 1.0 }
      ) do
        @empty_view = text_view(
          text: 'لا توجد بيانات محفوظة بعد. ارجع إلى الشاشة الرئيسية وأدخل اسماً ثم اضغط «حفظ».',
          text_color: TEXT_SECONDARY,
          text_size: 15.0,
          gravity: Java::android.view.Gravity::CENTER,
          padding: [dp(16), dp(24), dp(16), dp(24)],
          visibility: Java::android.view.View::GONE,
          layout: { width: :match_parent, height: :wrap_content }
        )
        style_rtl(@empty_view)

        @records_list = list_view(
          list: Java::java.util.ArrayList.new,
          divider_height: dp(1),
          layout: { width: :match_parent, height: :match_parent }
        )
        style_rtl(@records_list, false)
      end
      list_card.setBackground(rounded_drawable(CARD_WHITE, 16, CARD_BORDER, 1))
      style_rtl(list_card, false)
    end

    style_rtl(root, false)
    self.content_view = root
  end

  def handle_refresh
    @refresh_count += 1
    load_records
    toast("تم تحديث السجلات (##{@refresh_count})")
  end

  def confirm_clear_records
    builder = Java::android.app.AlertDialog::Builder.new(self)
    builder.setTitle('تأكيد مسح السجلات')
    builder.setMessage('هل تريد حذف جميع السجلات المحفوظة من قاعدة بيانات SQLite؟')
    builder.setPositiveButton('حذف') do |_dialog, _which|
      @db.clear_entries
      load_records
      toast('تم مسح جميع السجلات')
    end
    builder.setNegativeButton('إلغاء', nil)
    dialog = builder.create
    dialog.show
  end

  def load_records
    result = @db.fetch_entries
    rows = result[:rows]
    formatted = rows.map do |r|
      "سجل ##{r[:id]} • #{r[:user_name]}\nتاريخ الحفظ: #{r[:saved_at]}"
    end

    @records_list.reload_list(formatted.dup)

    if rows.empty?
      @empty_view.setVisibility(Java::android.view.View::VISIBLE)
      @records_list.setVisibility(Java::android.view.View::GONE)
    else
      @empty_view.setVisibility(Java::android.view.View::GONE)
      @records_list.setVisibility(Java::android.view.View::VISIBLE)
    end

    @summary_view.setText(
      "Ruby #{RUBY_VERSION} (JRuby #{RubyRuntimeProbe.jruby_version_string}) • السجلات: #{rows.size} • زمن القراءة: #{AppMetrics.format_ms(result[:elapsed_ms])} • تحديثات: #{@refresh_count}"
    )
  end
end
