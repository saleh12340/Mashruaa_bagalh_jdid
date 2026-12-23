require 'bigdecimal'

module UiTheme
  PRIMARY_BLUE = -14782485     # 0xFF1E6FEB
  DARK_BLUE = -15774564        # 0xFF0F4C9C
  HEADER_SUBTEXT = -2162689    # 0xFFDEEFFF
  LIGHT_BG = -657414           # 0xFFF5F7FA
  CARD_WHITE = -1              # 0xFFFFFFFF
  CARD_BORDER = -2432023       # 0xFFDCE3E9
  TEXT_PRIMARY = -15195858     # 0xFF18222E
  TEXT_SECONDARY = -10917260   # 0xFF596A74
  SECONDARY_BG = -1575943      # 0xFFE7F0F9
  ACCENT_BG = -1051660         # 0xFFEFF3F4
  GREEN_MAIN = -14112955       # 0xFF28A745
  GREEN_BG = -1377558          # 0xFFEAF7EE
  GREEN_TEXT = -15035325       # 0xFF1A9443
  RED_MAIN = -2345659          # 0xFFDC3545
  RED_BG = -70420              # 0xFFFDECEC
  RED_TEXT = -4510150          # 0xFFBB2E3A
  AMBER_BG = -7321             # 0xFFFFF8E7
  AMBER_TEXT = -5875968        # 0xFFA65E00
  WHITE = -1                   # 0xFFFFFFFF

  ARABIC_DIGITS_SRC = '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹'.freeze
  ENGLISH_DIGITS_DST = '01234567890123456789'.freeze

  @font_mutex = Mutex.new
  @amiri_regular = nil
  @amiri_bold = nil

  module_function

  def dp(context, value)
    (value * context.getResources.getDisplayMetrics.density).round
  end

  def rounded_drawable(context, bg_color, radius_dp = 14, border_color = nil, border_dp = 1)
    d = Java::android.graphics.drawable.GradientDrawable.new
    d.setColor(bg_color)
    d.setCornerRadius(dp(context, radius_dp).to_f)
    d.setStroke(dp(context, border_dp), border_color) if border_color
    d
  end

  def style_rtl(view, text_align_right = true)
    return view unless defined?(Java::android.view.View)

    view.setLayoutDirection(Java::android.view.View::LAYOUT_DIRECTION_RTL)
    if text_align_right && view.respond_to?(:setTextDirection)
      view.setTextDirection(Java::android.view.View::TEXT_DIRECTION_RTL)
    end
    view
  end

  def amiri_typeface(context, bold = false)
    return nil unless defined?(Java::android.graphics.Typeface)

    @font_mutex.synchronize do
      if @amiri_regular.nil? && context
        begin
          font_id = Java::com.ruboto.android11.test.R::font::amiri
          base = context.getResources.getFont(font_id)
          if base
            @amiri_regular = base
            @amiri_bold = Java::android.graphics.Typeface.create(base, Java::android.graphics.Typeface::BOLD)
          end
        rescue StandardError
          @amiri_regular = Java::android.graphics.Typeface::DEFAULT
          @amiri_bold = Java::android.graphics.Typeface::DEFAULT_BOLD
        end
      end
      bold ? (@amiri_bold || Java::android.graphics.Typeface::DEFAULT_BOLD) : (@amiri_regular || Java::android.graphics.Typeface::DEFAULT)
    end
  end

  def apply_font(view, context, bold = false)
    return view unless view && view.respond_to?(:setTypeface)

    tf = amiri_typeface(context, bold)
    view.setTypeface(tf) if tf
    view
  end

  def english_digits(text)
    text.to_s.tr(ARABIC_DIGITS_SRC, ENGLISH_DIGITS_DST)
  end

  def format_decimal(value, scale = 2)
    normalized = english_digits(value.to_s).strip
    bd = BigDecimal(normalized.empty? ? '0' : normalized).round(scale, BigDecimal::ROUND_HALF_UP)
    raw = bd.to_s('F')
    return raw if scale <= 0

    whole, frac = raw.split('.', 2)
    frac = frac.to_s.ljust(scale, '0')[0, scale]
    "#{whole}.#{frac}"
  rescue StandardError
    scale <= 0 ? '0' : "0.#{'0' * scale}"
  end

  def format_money(value, currency = 'ر.ي')
    text = format_decimal(value, 2)
    currency.to_s.strip.empty? ? text : "#{text} #{currency}"
  rescue StandardError
    "0.00 #{currency}"
  end

  def click_listener_class
    @click_listener_class ||= Class.new do
      include Java::android.view.View::OnClickListener

      def initialize(context, &block)
        @context = context
        @block = block
      end

      def onClick(_view)
        @block.call
      rescue Exception => e
        AppMetrics.record_error('UiTheme.bind_click', e)
        UiTheme.show_error_dialog(@context, 'تعذر تنفيذ العملية', e)
      end
    end
  end

  def bind_click(view, context, &block)
    return view unless view

    if defined?(Java::android.view.View::OnClickListener)
      view.setOnClickListener(click_listener_class.new(context, &block))
    end
    view
  end

  def launch_activity(context, java_class, extras = {})
    intent = Java::android.content.Intent.new(context, java_class.java_class)
    extras.each { |k, v| intent.putExtra(k.to_s, v.to_s) } if extras
    context.startActivity(intent)
  end

  def show_error_dialog(context, title_text, error)
    return unless context

    detail = if error.respond_to?(:message)
               "#{error.class}: #{error.message}"
             else
               error.to_s
             end
    if defined?(Java::android.app.AlertDialog)
      builder = Java::android.app.AlertDialog::Builder.new(context)
      builder.setTitle(title_text)
      builder.setMessage(detail)
      builder.setPositiveButton('حسناً', nil)
      builder.create.show
    end
  rescue Exception
    nil
  end
end
