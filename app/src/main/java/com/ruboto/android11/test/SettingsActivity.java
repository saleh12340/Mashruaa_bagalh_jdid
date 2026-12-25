package com.ruboto.android11.test;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.os.Bundle;
import android.view.View;
import android.widget.Button;
import android.widget.Toast;

import androidx.annotation.NonNull;

import com.ruboto.android11.test.core.AppMetrics;
import com.ruboto.android11.test.core.UiUtils;
import com.ruboto.android11.test.data.DatabaseManager;
import com.ruboto.android11.test.data.Models.SettingsData;
import com.ruboto.android11.test.databinding.ActivitySettingsBinding;

import java.util.Map;

/**
 * Pure Java store settings screen persisted atomically to SQLite settings table.
 */
public class SettingsActivity extends Activity {

    private static final String STATE_STORE_NAME = "state_store_name";
    private static final String STATE_CURRENCY = "state_currency";
    private static final String STATE_PAPER = "state_paper";
    private static final String STATE_DEDUCT = "state_deduct";

    private ActivitySettingsBinding binding;
    private String selectedPaper = "80mm";
    private String selectedDeduct = "1";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        try {
            binding = ActivitySettingsBinding.inflate(getLayoutInflater());
            setContentView(binding.getRoot());

            binding.btnBack.setOnClickListener(v -> finish());
            binding.btnOpenDiagnostics.setOnClickListener(v ->
                    startActivity(new Intent(this, DiagnosticsActivity.class)));

            binding.btnPaper58.setOnClickListener(v -> {
                selectedPaper = "58mm";
                updateToggleStyles();
            });
            binding.btnPaper80.setOnClickListener(v -> {
                selectedPaper = "80mm";
                updateToggleStyles();
            });
            binding.btnDeductYes.setOnClickListener(v -> {
                selectedDeduct = "1";
                updateToggleStyles();
            });
            binding.btnDeductNo.setOnClickListener(v -> {
                selectedDeduct = "0";
                updateToggleStyles();
            });
            binding.btnSaveSettings.setOnClickListener(v -> saveSettingsAsync());

            if (savedInstanceState != null) {
                binding.etStoreName.setText(savedInstanceState.getString(STATE_STORE_NAME, ""));
                binding.etCurrencySymbol.setText(savedInstanceState.getString(STATE_CURRENCY, "ر.ي"));
                selectedPaper = savedInstanceState.getString(STATE_PAPER, "80mm");
                selectedDeduct = savedInstanceState.getString(STATE_DEDUCT, "1");
                updateToggleStyles();
            } else {
                loadSettingsAsync();
            }
        } catch (Throwable e) {
            AppMetrics.recordError("SettingsActivity.onCreate", e);
            UiUtils.renderErrorScreen(this, "تعذر فتح الإعدادات", e);
        }
    }

    @Override
    protected void onSaveInstanceState(@NonNull Bundle outState) {
        super.onSaveInstanceState(outState);
        if (binding != null) {
            outState.putString(STATE_STORE_NAME, textOf(binding.etStoreName));
            outState.putString(STATE_CURRENCY, textOf(binding.etCurrencySymbol));
        }
        outState.putString(STATE_PAPER, selectedPaper);
        outState.putString(STATE_DEDUCT, selectedDeduct);
    }

    private void loadSettingsAsync() {
        UiUtils.runInBackground(() -> {
            try {
                Map<String, String> settings = DatabaseManager.getInstance(this).allSettings();
                String storeName = settings.getOrDefault("store_name", "بقالة العزي للمواد الغذائية");
                String currency = settings.getOrDefault("currency_symbol", "ر.ي");
                String paper = settings.getOrDefault("printer_paper_width", "80mm");
                String deduct = settings.getOrDefault("free_invoice_deduct_stock", "1");

                UiUtils.runOnMain(() -> {
                    if (UiUtils.isActivityAlive(this) && binding != null) {
                        binding.etStoreName.setText(storeName);
                        binding.etCurrencySymbol.setText(currency);
                        selectedPaper = "58mm".equals(paper) ? "58mm" : "80mm";
                        selectedDeduct = "0".equals(deduct) ? "0" : "1";
                        updateToggleStyles();
                    }
                });
            } catch (Throwable e) {
                AppMetrics.recordError("SettingsActivity.load", e);
                UiUtils.runOnMain(() -> {
                    if (UiUtils.isActivityAlive(this)) {
                        UiUtils.showErrorDialog(this, "تعذر قراءة الإعدادات", e);
                    }
                });
            }
        });
    }

    private void saveSettingsAsync() {
        String storeName = textOf(binding.etStoreName);
        String currency = textOf(binding.etCurrencySymbol);
        String paper = selectedPaper;
        String deduct = selectedDeduct;
        binding.btnSaveSettings.setEnabled(false);

        UiUtils.runInBackground(() -> {
            try {
                SettingsData saved = DatabaseManager.getInstance(this)
                        .saveStoreSettings(storeName, currency, paper, deduct);
                UiUtils.runOnMain(() -> {
                    if (UiUtils.isActivityAlive(this) && binding != null) {
                        binding.btnSaveSettings.setEnabled(true);
                        binding.tvSaveStatus.setVisibility(View.VISIBLE);
                        binding.tvSaveStatus.setTextColor(getColor(R.color.green_text));
                        binding.tvSaveStatus.setText(
                                "تم حفظ الإعدادات بنجاح (" + AppMetrics.formatMs(saved.elapsedMs) + ")\n"
                                        + "الاسم: " + saved.storeName + " | العملة: " + saved.currencySymbol
                                        + " | الورق: " + saved.printerPaperWidth
                        );
                        Toast.makeText(this, "تم حفظ الإعدادات في SQLite", Toast.LENGTH_SHORT).show();
                    }
                });
            } catch (Throwable e) {
                AppMetrics.recordError("SettingsActivity.save", e);
                UiUtils.runOnMain(() -> {
                    if (UiUtils.isActivityAlive(this) && binding != null) {
                        binding.btnSaveSettings.setEnabled(true);
                        binding.tvSaveStatus.setVisibility(View.VISIBLE);
                        binding.tvSaveStatus.setTextColor(getColor(R.color.red_text));
                        binding.tvSaveStatus.setText(e.getMessage() == null ? "تعذر الحفظ" : e.getMessage());
                    }
                });
            }
        });
    }

    private void updateToggleStyles() {
        applyToggleStyle(binding.btnPaper58, "58mm".equals(selectedPaper));
        applyToggleStyle(binding.btnPaper80, "80mm".equals(selectedPaper));
        applyToggleStyle(binding.btnDeductYes, "1".equals(selectedDeduct));
        applyToggleStyle(binding.btnDeductNo, "0".equals(selectedDeduct));
    }

    private void applyToggleStyle(Button button, boolean selected) {
        if (selected) {
            button.setBackgroundResource(R.drawable.bg_btn_blue);
            button.setTextColor(Color.WHITE);
        } else {
            button.setBackgroundResource(R.drawable.bg_btn_slate);
            button.setTextColor(getColor(R.color.dark_blue));
        }
    }

    private String textOf(android.widget.EditText editText) {
        return editText.getText() == null ? "" : editText.getText().toString();
    }
}
