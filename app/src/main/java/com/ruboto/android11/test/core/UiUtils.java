package com.ruboto.android11.test.core;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Context;
import android.graphics.Color;
import android.graphics.Typeface;
import android.os.Handler;
import android.os.Looper;
import android.util.TypedValue;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import com.ruboto.android11.test.R;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Pure Java formatting, BigDecimal normalization, RTL/font utilities,
 * background executor, and safe error presentation helpers.
 */
public final class UiUtils {

    private static final String ARABIC_DIGITS = "٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹";
    private static final String ENGLISH_DIGITS = "01234567890123456789";

    private static final Object FONT_LOCK = new Object();
    private static Typeface amiriRegular;
    private static Typeface amiriBold;

    private static final ExecutorService BG_EXECUTOR = Executors.newSingleThreadExecutor(r -> {
        Thread t = new Thread(r, "alizzi-db-worker");
        t.setDaemon(true);
        return t;
    });

    private static volatile Handler mainHandler;

    private UiUtils() {
    }

    public static void runInBackground(Runnable task) {
        BG_EXECUTOR.execute(task);
    }

    private static Handler getMainHandler() {
        Handler local = mainHandler;
        if (local == null) {
            synchronized (UiUtils.class) {
                local = mainHandler;
                if (local == null) {
                    local = new Handler(Looper.getMainLooper());
                    mainHandler = local;
                }
            }
        }
        return local;
    }

    public static void runOnMain(Runnable task) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            task.run();
        } else {
            getMainHandler().post(task);
        }
    }

    public static boolean isActivityAlive(Activity activity) {
        return activity != null && !activity.isFinishing() && !activity.isDestroyed();
    }

    public static String englishDigits(String input) {
        if (input == null || input.isEmpty()) {
            return "";
        }
        StringBuilder sb = new StringBuilder(input.length());
        for (int i = 0; i < input.length(); i++) {
            char ch = input.charAt(i);
            int idx = ARABIC_DIGITS.indexOf(ch);
            sb.append(idx >= 0 ? ENGLISH_DIGITS.charAt(idx) : ch);
        }
        return sb.toString();
    }

    public static String normalizeDecimalStr(String raw, int scale, String fieldLabel, boolean allowZero) {
        String cleaned = englishDigits(raw == null ? "" : raw).trim();
        if (cleaned.isEmpty() && allowZero) {
            cleaned = "0";
        }
        if (cleaned.isEmpty()) {
            throw new IllegalArgumentException("يرجى إدخال " + fieldLabel + " بشكل صحيح");
        }
        final BigDecimal bd;
        try {
            bd = new BigDecimal(cleaned);
        } catch (NumberFormatException e) {
            throw new IllegalArgumentException("يرجى إدخال " + fieldLabel + " رقمي صحيح");
        }
        if (bd.signum() < 0) {
            throw new IllegalArgumentException(fieldLabel + " لا يمكن أن يكون سالباً");
        }
        if (!allowZero && bd.signum() == 0) {
            throw new IllegalArgumentException(fieldLabel + " يجب أن يكون أكبر من صفر");
        }
        BigDecimal rounded = bd.setScale(scale, RoundingMode.HALF_UP);
        String plain = rounded.toPlainString();
        if (scale == 3 && plain.indexOf('.') >= 0) {
            return plain.replaceAll("\\.0+$", "").replaceAll("(\\.\\d*?)0+$", "$1");
        }
        return plain;
    }

    public static String formatDecimal(String value, int scale) {
        try {
            String cleaned = englishDigits(value == null ? "" : value).trim();
            BigDecimal bd = new BigDecimal(cleaned.isEmpty() ? "0" : cleaned)
                    .setScale(scale, RoundingMode.HALF_UP);
            return bd.toPlainString();
        } catch (Exception ignored) {
            return scale <= 0 ? "0" : "0." + repeat('0', scale);
        }
    }

    public static String formatMoney(String value, String currency) {
        String formatted = formatDecimal(value, 2);
        String cleanCurrency = currency == null ? "" : currency.trim();
        return cleanCurrency.isEmpty() ? formatted : formatted + " " + cleanCurrency;
    }

    private static String repeat(char ch, int count) {
        StringBuilder sb = new StringBuilder(count);
        for (int i = 0; i < count; i++) {
            sb.append(ch);
        }
        return sb.toString();
    }

    public static int dp(Context context, float value) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP,
                value,
                context.getResources().getDisplayMetrics()
        ));
    }

    public static Typeface amiriTypeface(Context context, boolean bold) {
        synchronized (FONT_LOCK) {
            if (amiriRegular == null && context != null) {
                try {
                    Typeface base = context.getResources().getFont(R.font.amiri);
                    amiriRegular = base;
                    amiriBold = Typeface.create(base, Typeface.BOLD);
                } catch (Throwable ignored) {
                    amiriRegular = Typeface.DEFAULT;
                    amiriBold = Typeface.DEFAULT_BOLD;
                }
            }
            return bold
                    ? (amiriBold != null ? amiriBold : Typeface.DEFAULT_BOLD)
                    : (amiriRegular != null ? amiriRegular : Typeface.DEFAULT);
        }
    }

    public static void applyFont(TextView view, Context context, boolean bold) {
        if (view != null && context != null) {
            view.setTypeface(amiriTypeface(context, bold));
        }
    }

    public static void showErrorDialog(Context context, String title, Throwable error) {
        if (context == null) {
            return;
        }
        String detail = buildErrorText(error);
        try {
            new AlertDialog.Builder(context)
                    .setTitle(title)
                    .setMessage(detail)
                    .setPositiveButton("حسناً", null)
                    .show();
        } catch (Throwable ignored) {
            // Avoid secondary crash if Activity window is already gone.
        }
    }

    public static void renderErrorScreen(Activity activity, String title, Throwable error) {
        if (activity == null) {
            return;
        }
        int pad = dp(activity, 20);
        ScrollView scroll = new ScrollView(activity);
        scroll.setBackgroundColor(Color.parseColor("#F4F7FB"));
        scroll.setFillViewport(true);
        scroll.setLayoutDirection(View.LAYOUT_DIRECTION_RTL);

        LinearLayout container = new LinearLayout(activity);
        container.setOrientation(LinearLayout.VERTICAL);
        container.setPadding(pad, pad, pad, pad);
        container.setLayoutDirection(View.LAYOUT_DIRECTION_RTL);

        TextView titleView = new TextView(activity);
        titleView.setText(title);
        titleView.setTextColor(Color.parseColor("#BB2E3A"));
        titleView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 20);
        applyFont(titleView, activity, true);
        container.addView(titleView);

        TextView detailView = new TextView(activity);
        detailView.setText(buildErrorText(error));
        detailView.setTextColor(Color.parseColor("#18222E"));
        detailView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        detailView.setTextIsSelectable(true);
        detailView.setPadding(0, dp(activity, 12), 0, dp(activity, 20));
        applyFont(detailView, activity, false);
        container.addView(detailView);

        Button backBtn = new Button(activity);
        backBtn.setText("العودة");
        backBtn.setAllCaps(false);
        backBtn.setMinHeight(dp(activity, 48));
        backBtn.setBackgroundColor(Color.parseColor("#1E6FEB"));
        backBtn.setTextColor(Color.WHITE);
        applyFont(backBtn, activity, true);
        backBtn.setOnClickListener(v -> activity.finish());
        container.addView(backBtn);

        scroll.addView(container);
        activity.setContentView(scroll);
    }

    private static String buildErrorText(Throwable error) {
        if (error == null) {
            return "حدث خطأ غير معروف.";
        }
        String msg = error.getMessage();
        return error.getClass().getSimpleName() + (msg == null || msg.trim().isEmpty() ? "" : ": " + msg.trim());
    }
}
