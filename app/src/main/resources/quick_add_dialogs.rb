require 'ui_theme'
require 'database_manager'
require 'app_metrics'

module QuickAddDialogs
  module_function

  def dialog_listener_class
    @dialog_listener_class ||= Class.new do
      include Java::android.content.DialogInterface::OnClickListener

      def initialize(context, &block)
        @context = context
        @block = block
      end

      def onClick(dialog, which)
        @block.call(dialog, which)
      rescue Exception => e
        AppMetrics.record_error('QuickAddDialogs.onClick', e)
        UiTheme.show_error_dialog(@context, 'تعذر تنفيذ العملية', e)
      end
    end
  end

  def show_menu(activity, db, on_saved = nil, &block)
    callback = on_saved || block
    options = [
      'إضافة صنف جديد للمخزون',
      'إضافة عميل جديد',
      'تسجيل مصروف سريع',
      'فتح إعدادات البقالة'
    ].to_java(:string)

    builder = Java::android.app.AlertDialog::Builder.new(activity)
    builder.setTitle('إضافة سريعة — بقالة العزي')
    listener = dialog_listener_class.new(activity) do |dialog, which|
      dialog.dismiss
      case which
      when 0
        show_add_item_dialog(activity, db, callback)
      when 1
        show_add_customer_dialog(activity, db, callback)
      when 2
        show_add_expense_dialog(activity, db, callback)
      when 3
        UiTheme.launch_activity(activity, Java::ComRubotoAndroid11Test::SettingsActivity)
      end
    end
    builder.setItems(options, listener)
    builder.setNegativeButton('إلغاء', nil)
    builder.create.show
  end

  def show_add_item_dialog(activity, db, on_saved)
    form, _pad = create_form_container(activity)
    name_input = add_field(form, activity, 'اسم الصنف', 'مثال: أرز بسمتي 10 كيلو')

    unit_label = add_label(form, activity, 'الوحدة')
    selected_unit = [DatabaseManager::SUPPORTED_UNITS.first]
    unit_btn = Java::android.widget.Button.new(activity)
    unit_btn.setText("الوحدة: #{selected_unit[0]}  ▾")
    unit_btn.setAllCaps(false)
    unit_btn.setMinHeight(UiTheme.dp(activity, 46))
    unit_btn.setTextColor(UiTheme::DARK_BLUE)
    unit_btn.setBackground(UiTheme.ripple_drawable(activity, UiTheme::SECONDARY_BG, 10, UiTheme::CARD_BORDER, 1))
    UiTheme.apply_font(unit_btn, activity, true)
    UiTheme.style_rtl(unit_btn)
    UiTheme.bind_click(unit_btn, activity) do
      units_arr = DatabaseManager::SUPPORTED_UNITS.to_java(:string)
      ub = Java::android.app.AlertDialog::Builder.new(activity)
      ub.setTitle('اختر وحدة القياس')
      ub.setItems(units_arr, dialog_listener_class.new(activity) do |d, idx|
        selected_unit[0] = DatabaseManager::SUPPORTED_UNITS[idx]
        unit_btn.setText("الوحدة: #{selected_unit[0]}  ▾")
        d.dismiss
      end)
      ub.create.show
    end
    form.addView(unit_btn)
    unit_label # keep reference

    price_input = add_field(form, activity, 'سعر البيع', '0.00', numeric: true)
    qty_input = add_field(form, activity, 'الكمية الافتتاحية', '0', numeric: true)

    show_save_dialog(activity, 'إضافة صنف جديد', form) do
      result = db.add_quick_item(
        name: name_input.getText.to_s,
        unit: selected_unit[0],
        sale_price: price_input.getText.to_s,
        stock_qty: qty_input.getText.to_s
      )
      on_saved.call("تمت إضافة الصنف: #{result[:name]}")
    end
  end

  def show_add_customer_dialog(activity, db, on_saved)
    form, _pad = create_form_container(activity)
    name_input = add_field(form, activity, 'اسم العميل', 'مثال: محمد سالم العزي')
    phone_input = add_field(form, activity, 'رقم الهاتف (اختياري)', '77XXXXXXX', phone: true)

    show_save_dialog(activity, 'إضافة عميل جديد', form) do
      result = db.add_quick_customer(
        name: name_input.getText.to_s,
        phone: phone_input.getText.to_s
      )
      on_saved.call("تمت إضافة العميل: #{result[:name]}")
    end
  end

  def show_add_expense_dialog(activity, db, on_saved)
    form, _pad = create_form_container(activity)
    cat_input = add_field(form, activity, 'نوع / بيان المصروف', 'مثال: كهرباء أو إيجار أو نقل')
    amount_input = add_field(form, activity, 'المبلغ', '0.00', numeric: true)
    desc_input = add_field(form, activity, 'ملاحظة (اختياري)', 'تفاصيل إضافية')

    show_save_dialog(activity, 'تسجيل مصروف سريع', form) do
      result = db.add_quick_expense(
        category: cat_input.getText.to_s,
        amount: amount_input.getText.to_s,
        description: desc_input.getText.to_s
      )
      on_saved.call("تم تسجيل المصروف: #{result[:category]}")
    end
  end

  def create_form_container(activity)
    pad = UiTheme.dp(activity, 16)
    scroll = Java::android.widget.ScrollView.new(activity)
    layout = Java::android.widget.LinearLayout.new(activity)
    layout.setOrientation(Java::android.widget.LinearLayout::VERTICAL)
    layout.setPadding(pad, UiTheme.dp(activity, 10), pad, UiTheme.dp(activity, 8))
    UiTheme.style_rtl(layout, false)
    scroll.addView(layout)
    [layout, scroll]
  end

  def add_label(parent, activity, text_str)
    tv = Java::android.widget.TextView.new(activity)
    tv.setText(text_str)
    tv.setTextColor(UiTheme::TEXT_PRIMARY)
    tv.setTextSize(13.5)
    tv.setPadding(0, UiTheme.dp(activity, 8), 0, UiTheme.dp(activity, 3))
    UiTheme.apply_font(tv, activity, true)
    UiTheme.style_rtl(tv)
    parent.addView(tv)
    tv
  end

  def add_field(parent, activity, label_str, hint_str, numeric: false, phone: false)
    add_label(parent, activity, label_str)
    et = Java::android.widget.EditText.new(activity)
    et.setHint(hint_str)
    et.setSingleLine(true)
    et.setTextSize(15.0)
    et.setTextColor(UiTheme::TEXT_PRIMARY)
    et.setHintTextColor(UiTheme::TEXT_SECONDARY)
    et.setMinHeight(UiTheme.dp(activity, 46))
    pad_h = UiTheme.dp(activity, 12)
    pad_v = UiTheme.dp(activity, 8)
    et.setPadding(pad_h, pad_v, pad_h, pad_v)
    et.setBackground(UiTheme.rounded_drawable(activity, UiTheme::LIGHT_BG, 10, UiTheme::CARD_BORDER, 1))
    et.setGravity(Java::android.view.Gravity::RIGHT | Java::android.view.Gravity::CENTER_VERTICAL)
    if numeric
      et.setInputType(Java::android.text.InputType::TYPE_CLASS_NUMBER | Java::android.text.InputType::TYPE_NUMBER_FLAG_DECIMAL)
    elsif phone
      et.setInputType(Java::android.text.InputType::TYPE_CLASS_PHONE)
    end
    UiTheme.apply_font(et, activity, false)
    UiTheme.style_rtl(et)
    parent.addView(et)
    et
  end

  def show_save_dialog(activity, title_text, form_layout, &on_confirm)
    scroll = form_layout.getParent
    builder = Java::android.app.AlertDialog::Builder.new(activity)
    builder.setTitle(title_text)
    builder.setView(scroll || form_layout)
    builder.setPositiveButton('حفظ', dialog_listener_class.new(activity) do |_d, _w|
      on_confirm.call
    end)
    builder.setNegativeButton('إلغاء', nil)
    builder.create.show
  end
end
