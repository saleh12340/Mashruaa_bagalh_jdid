require 'ruboto/activity'
require 'ruboto/widget'
require 'ruboto/toast'
require 'app_metrics'
require 'ui_theme'
require 'database_manager'

ruboto_import_widgets :Button, :LinearLayout, :ScrollView, :TextView

class SectionStatusActivity
  def onCreate(bundle)
    super
    @section_key = if bundle && bundle.getString('section_key')
                     bundle.getString('section_key')
                   elsif intent && intent.getStringExtra('section_key')
                     intent.getStringExtra('section_key')
                   else
                     'items'
                   end

    @db = DatabaseManager.new(self)
    @status = @db.section_status(@section_key)
    setTitle(@status[:title])
    build_ui
  rescue Exception => e
    AppMetrics.record_error('SectionStatusActivity.onCreate', e)
    UiTheme.render_error_screen(self, 'خطأ في فتح القسم', e)
  end

  def onSaveInstanceState(out_state)
    super
    out_state.putString('section_key', @section_key.to_s) if out_state
  end

  def onDestroy
    @db.close if @db
    super
  end

  private

  def build_ui
    pad = UiTheme.dp(self, 16)
    gap = UiTheme.dp(self, 12)
    integrity = @db.last_integrity || @db.integrity_check
    currency = @db.get_setting('currency_symbol', 'ر.ي')

    root = scroll_view(
      background_color: UiTheme::LIGHT_BG,
      fill_viewport: true
    ) do
      linear_layout(
        orientation: Java::android.widget.LinearLayout::VERTICAL,
        padding: [pad, pad, pad, UiTheme.dp(self, 24)],
        layout: { width: :match_parent, height: :wrap_content }
      ) do
        header = linear_layout(
          orientation: Java::android.widget.LinearLayout::VERTICAL,
          padding: [pad, UiTheme.dp(self, 16), pad, UiTheme.dp(self, 16)],
          layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, gap] }
        ) do
          title_tv = text_view(
            text: @status[:title],
            text_color: UiTheme::WHITE,
            text_size: 20.5,
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 3)] }
          )
          UiTheme.apply_font(title_tv, self, true)
          UiTheme.style_rtl(title_tv)

          sub_tv = text_view(
            text: @status[:subtitle],
            text_color: UiTheme::HEADER_SUBTEXT,
            text_size: 13.0,
            layout: { width: :match_parent, height: :wrap_content }
          )
          UiTheme.apply_font(sub_tv, self, false)
          UiTheme.style_rtl(sub_tv)
        end
        header.setBackground(UiTheme.gradient_drawable(self, UiTheme::DARK_BLUE, UiTheme::HEADER_END, 16))
        UiTheme.style_rtl(header, false)

        info_card = linear_layout(
          orientation: Java::android.widget.LinearLayout::VERTICAL,
          padding: [pad, pad, pad, pad],
          layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, gap] }
        ) do
          badge = text_view(
            text: "حالة القسم: #{@status[:phase]}",
            text_color: UiTheme::GREEN_TEXT,
            text_size: 13.5,
            padding: [UiTheme.dp(self, 12), UiTheme.dp(self, 9), UiTheme.dp(self, 12), UiTheme.dp(self, 9)],
            layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 10)] }
          )
          badge.setBackground(UiTheme.rounded_drawable(self, UiTheme::GREEN_BG, 10))
          UiTheme.apply_font(badge, self, true)
          UiTheme.style_rtl(badge)

          table_lines = [
            "قاعدة البيانات: #{integrity[:ok] ? 'سليمة ومتصلة' : 'يوجد تنبيه'} (الإصدار #{integrity[:schema_version]})"
          ]
          @status[:tables].each do |tbl|
            table_lines << "• #{tbl[:label]}: #{tbl[:count]}"
          end

          tables_tv = text_view(
            text: UiTheme.english_digits(table_lines.join("\n")),
            text_color: UiTheme::TEXT_PRIMARY,
            text_size: 13.5,
            padding: [UiTheme.dp(self, 12), UiTheme.dp(self, 10), UiTheme.dp(self, 12), UiTheme.dp(self, 10)],
            layout: { width: :match_parent, height: :wrap_content }
          )
          tables_tv.setBackground(UiTheme.rounded_drawable(self, UiTheme::LIGHT_BG, 10, UiTheme::CARD_BORDER, 1))
          UiTheme.apply_font(tables_tv, self, false)
          UiTheme.style_rtl(tables_tv)
        end
        info_card.setBackground(UiTheme.rounded_drawable(self, UiTheme::CARD_WHITE, 16, UiTheme::CARD_BORDER, 1))
        UiTheme.style_rtl(info_card, false)

        build_recent_records_card(currency, gap)

        back_btn = button(
          text: 'العودة إلى الشاشة الرئيسية',
          text_color: UiTheme::WHITE,
          text_size: 15.0,
          all_caps: false,
          min_height: UiTheme.dp(self, 48),
          layout: { width: :match_parent, height: :wrap_content }
        )
        back_btn.setBackground(UiTheme.ripple_drawable(self, UiTheme::PRIMARY_BLUE, 12, nil, 0, 0x33FFFFFF))
        UiTheme.apply_font(back_btn, self, true)
        UiTheme.bind_click(back_btn, self) { finish }
      end
    end

    @scroll_root = root
    UiTheme.style_rtl(root, false)
    self.content_view = root
  end

  def build_recent_records_card(currency, bottom_margin)
    rows = case @section_key
           when 'items'
             @db.recent_items(15).map do |r|
               "• #{r['name']} (#{r['unit']}) — #{UiTheme.format_money(r['sale_price'], currency)} | الكمية: #{r['stock_qty']}"
             end
           when 'customers'
             @db.recent_customers(15).map do |r|
               phone_txt = r['phone'].to_s.empty? ? 'بدون هاتف' : r['phone']
               "• #{r['name']} — #{phone_txt} | الرصيد: #{UiTheme.format_money(r['current_balance'], currency)}"
             end
           when 'accounts'
             @db.recent_expenses(15).map do |r|
               "• #{r['category']} — #{UiTheme.format_money(r['amount'], currency)} (#{r['expense_date']})"
             end
           else
             nil
           end
    return if rows.nil?

    pad = UiTheme.dp(self, 16)
    card = linear_layout(
      orientation: Java::android.widget.LinearLayout::VERTICAL,
      padding: [pad, pad, pad, pad],
      layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, bottom_margin] }
    ) do
      heading = text_view(
        text: 'أحدث السجلات المحفوظة في SQLite',
        text_color: UiTheme::DARK_BLUE,
        text_size: 14.5,
        layout: { width: :match_parent, height: :wrap_content, margins: [0, 0, 0, UiTheme.dp(self, 8)] }
      )
      UiTheme.apply_font(heading, self, true)
      UiTheme.style_rtl(heading)

      body_text = if rows.empty?
                    'لا توجد سجلات بعد. يمكنك الإضافة فوراً من زر «+ إضافة سريعة» في الشاشة الرئيسية.'
                  else
                    UiTheme.english_digits(rows.join("\n"))
                  end
      body_tv = text_view(
        text: body_text,
        text_color: rows.empty? ? UiTheme::TEXT_SECONDARY : UiTheme::TEXT_PRIMARY,
        text_size: 13.5,
        layout: { width: :match_parent, height: :wrap_content }
      )
      UiTheme.apply_font(body_tv, self, false)
      UiTheme.style_rtl(body_tv)
    end
    card.setBackground(UiTheme.rounded_drawable(self, UiTheme::CARD_WHITE, 16, UiTheme::CARD_BORDER, 1))
    UiTheme.style_rtl(card, false)
  end
end
