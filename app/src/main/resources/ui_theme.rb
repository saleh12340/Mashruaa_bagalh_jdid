require 'bigdecimal'

module UiTheme
  PRIMARY_BLUE = -14782485     # 0xFF1E6FEB
  DARK_BLUE = -15909990        # 0xFF0D3B7A
  HEADER_END = -14782485       # 0xFF1E6FEB
  HEADER_SUBTEXT = -2162689    # 0xFFDEEFFF
  LIGHT_BG = -722949           # 0xFFF4F7FB
  CARD_WHITE = -1              # 0xFFFFFFFF
  CARD_BORDER = -1643278       # 0xFFE6ECF2
  FEATURED_BORDER = -10185985  # 0xFF6495FF
  TEXT_PRIMARY = -15195858     # 0xFF18222E
  TEXT_SECONDARY = -10193796   # 0xFF64748B
  SECONDARY_BG = -1444100      # 0xFFE9F2FC
  ACCENT_BG = -985605          # 0xFFF0F5FB
  GREEN_MAIN = -14112955       # 0xFF28A745
  GREEN_BG = -1509135          # 0xFFE8F8F1
  GREEN_TEXT = -15757995       # 0xFF0F8D55
  RED_MAIN = -2345659          # 0xFFDC3545
  RED_BG = -70420              # 0xFFFDECEC
  RED_TEXT = -4510150          # 0xFFBB2E3A
  AMBER_BG = -10008            # 0xFFFFF8E8
  AMBER_TEXT = -4427776        # 0xFFBC6C00
  TEAL_BG = -1576971           # 0xFFE7F6F5
  TEAL_TEXT = -15762066        # 0xFF0F7D6E
  INDIGO_BG = -1182977         # 0xFFEDF2FF
  INDIGO_TEXT = -12625978      # 0xFF3F51B5
  SLATE_BG = -920329           # 0xFFF1F5F9
  SLATE_TEXT = -12101016       # 0xFF475569
  GLASS_BG = 0x26FFFFFF
  GLASS_BORDER = 0x47FFFFFF
  RIPPLE_LIGHT = 0x1A1E6FEB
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

  def gradient_drawable(context, start_color, end_color, radius_dp = 18)
    d = Java::android.graphics.drawable.GradientDrawable.new(
      Java::android.graphics.drawable.GradientDrawable::Orientation::TL_BR,
      [start_color, end_color].to_java(:int)
    )
    d.setCornerRadius(dp(context, radius_dp).to_f)
    d
  end

  def ripple_drawable(context, bg_color, radius_dp = 16, border_color = nil, border_dp = 1, ripple_color = RIPPLE_LIGHT)
    content = rounded_drawable(context, bg_color, radius_dp, border_color, border_dp)
    return content unless defined?(Java::android.graphics.drawable.RippleDrawable)

    mask = rounded_drawable(context, WHITE, radius_dp)
    csl = Java::android.content.res.ColorStateList.valueOf(ripple_color)
    Java::android.graphics.drawable.RippleDrawable.new(csl, content, mask)
  rescue Exception
    content
  end

  def set_rtl_margins(view, context, start_dp = 0, top_dp = 0, end_dp = 0, bottom_dp = 0)
    return view unless view && view.respond_to?(:getLayoutParams)

    lp = view.getLayoutParams
    return view unless lp

    if lp.respond_to?(:setMargins)
      lp.setMargins(0, dp(context, top_dp), 0, dp(context, bottom_dp))
    end
    lp.setMarginStart(dp(context, start_dp)) if lp.respond_to?(:setMarginStart)
    lp.setMarginEnd(dp(context, end_dp)) if lp.respond_to?(:setMarginEnd)
    view.setLayoutParams(lp)
    view
  end

  def set_elevation(view, context, dp_value)
    return view unless view && view.respond_to?(:setElevation)

    view.setElevation(dp(context, dp_value).to_f)
    view
  end

  def tinted_icon(context, res_name, tint_color, size_dp = 22)
    return nil unless defined?(Java::android.widget.ImageView)

    iv = Java::android.widget.ImageView.new(context)
    drawable_cls = Java::com.ruboto.android11.test.R::drawable
    res_id = drawable_cls.public_send(res_name.to_sym)
    iv.setImageResource(res_id)
    iv.setColorFilter(tint_color, Java::android.graphics.PorterDuff::Mode::SRC_IN)
    iv.setScaleType(Java::android.widget.ImageView::ScaleType::FIT_CENTER)
    px = dp(context, size_dp)
    lp = Java::android.widget.LinearLayout::LayoutParams.new(px, px)
    iv.setLayoutParams(lp)
    iv.setImportantForAccessibility(Java::android.view.View::IMPORTANT_FOR_ACCESSIBILITY_NO)
    iv
  rescue Exception => e
    AppMetrics.record_error("UiTheme.tinted_icon(#{res_name})", e)
    nil
  end

  def animate_enter(view, context, delay_ms = 0, offset_dp = 10, duration_ms = 220)
    return view unless view && view.respond_to?(:animate)

    view.setAlpha(0.0)
    view.setTranslationY(dp(context, offset_dp).to_f)
    anim = view.animate
    anim.alpha(1.0)
    anim.translationY(0.0)
    anim.setStartDelay(delay_ms.to_i)
    anim.setDuration(duration_ms.to_i)
    if defined?(Java::android.view.animation.DecelerateInterpolator)
      anim.setInterpolator(Java::android.view.animation.DecelerateInterpolator.new)
    end
    anim.start
    view
  rescue Exception
    view.setAlpha(1.0) if view.respond_to?(:setAlpha)
    view.setTranslationY(0.0) if view.respond_to?(:setTranslationY)
    view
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
    if context.respond_to?(:overridePendingTransition) && defined?(Java::android.R)
      context.overridePendingTransition(Java::android.R::anim::fade_in, Java::android.R::anim::fade_out)
    end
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

  def render_error_screen(activity, title_text, error)
    return unless activity && defined?(Java::android.widget.ScrollView)

    detail = if error.respond_to?(:message)
               "#{error.class}: #{error.message}"
             else
               error.to_s
             end
    pad = dp(activity, 20)
    scroll = Java::android.widget.ScrollView.new(activity)
    scroll.setBackgroundColor(LIGHT_BG)
    scroll.setFillViewport(true)

    panel = Java::android.widget.LinearLayout.new(activity)
    panel.setOrientation(Java::android.widget.LinearLayout::VERTICAL)
    panel.setGravity(Java::android.view.Gravity::CENTER)
    panel.setPadding(pad, pad, pad, pad)

    card = Java::android.widget.LinearLayout.new(activity)
    card.setOrientation(Java::android.widget.LinearLayout::VERTICAL)
    card.setPadding(pad, pad, pad, pad)
    card.setBackground(rounded_drawable(activity, CARD_WHITE, 16, RED_MAIN, 1))

    title_tv = Java::android.widget.TextView.new(activity)
    title_tv.setText(title_text.to_s)
    title_tv.setTextColor(RED_TEXT)
    title_tv.setTextSize(19.0)
    apply_font(title_tv, activity, true)
    style_rtl(title_tv)
    card.addView(title_tv)

    msg_tv = Java::android.widget.TextView.new(activity)
    msg_tv.setText(detail)
    msg_tv.setTextColor(TEXT_PRIMARY)
    msg_tv.setTextSize(13.5)
    msg_tv.setTextIsSelectable(true)
    msg_tv.setPadding(0, dp(activity, 10), 0, dp(activity, 16))
    apply_font(msg_tv, activity, false)
    style_rtl(msg_tv)
    card.addView(msg_tv)

    back_btn = Java::android.widget.Button.new(activity)
    back_btn.setText('رجوع')
    back_btn.setTextColor(WHITE)
    back_btn.setAllCaps(false)
    back_btn.setMinHeight(dp(activity, 48))
    back_btn.setBackground(ripple_drawable(activity, PRIMARY_BLUE, 12, nil, 0, 0x33FFFFFF))
    apply_font(back_btn, activity, true)
    bind_click(back_btn, activity) { activity.finish }
    card.addView(back_btn)

    style_rtl(card, false)
    panel.addView(card)
    style_rtl(panel, false)
    scroll.addView(panel)
    style_rtl(scroll, false)
    activity.setContentView(scroll)
  rescue Exception
    show_error_dialog(activity, title_text, error)
  end
end
