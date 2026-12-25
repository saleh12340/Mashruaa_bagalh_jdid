package com.ruboto.android11.test;

import android.app.Activity;
import android.app.AlertDialog;
import android.os.Bundle;
import android.view.View;
import android.widget.Toast;

import androidx.annotation.NonNull;
import androidx.recyclerview.widget.LinearLayoutManager;

import com.ruboto.android11.test.core.AppMetrics;
import com.ruboto.android11.test.core.UiUtils;
import com.ruboto.android11.test.data.DatabaseManager;
import com.ruboto.android11.test.data.Models.SavedEntry;
import com.ruboto.android11.test.databinding.ActivitySavedRecordsBinding;
import com.ruboto.android11.test.ui.QuickAddDialogs;
import com.ruboto.android11.test.ui.SavedEntriesAdapter;

import java.util.List;

/**
 * Pure Java viewer for legacy test_entries records preserved untouched from Ruboto/Ruby.
 */
public class SavedRecordsActivity extends Activity {

    private static final String STATE_REFRESH_COUNT = "state_refresh_count";

    private ActivitySavedRecordsBinding binding;
    private SavedEntriesAdapter adapter;
    private int refreshCount = 0;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (savedInstanceState != null) {
            refreshCount = savedInstanceState.getInt(STATE_REFRESH_COUNT, 0);
        }
        try {
            binding = ActivitySavedRecordsBinding.inflate(getLayoutInflater());
            setContentView(binding.getRoot());

            adapter = new SavedEntriesAdapter();
            binding.rvSavedEntries.setLayoutManager(new LinearLayoutManager(this));
            binding.rvSavedEntries.setAdapter(adapter);

            binding.btnBack.setOnClickListener(v -> finish());
            binding.btnAddEntry.setOnClickListener(v ->
                    QuickAddDialogs.showEntryDialog(this, this::loadEntriesAsync));
            binding.btnRefresh.setOnClickListener(v -> {
                refreshCount++;
                loadEntriesAsync();
            });
            binding.btnClearAll.setOnClickListener(v -> confirmClearAll());

            loadEntriesAsync();
        } catch (Throwable e) {
            AppMetrics.recordError("SavedRecordsActivity.onCreate", e);
            UiUtils.renderErrorScreen(this, "تعذر فتح السجلات المحفوظة", e);
        }
    }

    @Override
    protected void onSaveInstanceState(@NonNull Bundle outState) {
        super.onSaveInstanceState(outState);
        outState.putInt(STATE_REFRESH_COUNT, refreshCount);
    }

    private void confirmClearAll() {
        new AlertDialog.Builder(this)
                .setTitle("تأكيد مسح السجلات")
                .setMessage("هل أنت متأكد من مسح جميع سجلات جدول test_entries فقط؟ لن تتأثر جداول البقالة الأخرى.")
                .setPositiveButton("نعم، مسح الكل", (d, w) -> UiUtils.runInBackground(() -> {
                    try {
                        DatabaseManager.getInstance(this).clearEntries();
                        UiUtils.runOnMain(() -> {
                            if (UiUtils.isActivityAlive(this)) {
                                Toast.makeText(this, "تم مسح سجلات test_entries", Toast.LENGTH_SHORT).show();
                                loadEntriesAsync();
                            }
                        });
                    } catch (Throwable e) {
                        AppMetrics.recordError("SavedRecordsActivity.clear", e);
                        UiUtils.runOnMain(() -> {
                            if (UiUtils.isActivityAlive(this)) {
                                UiUtils.showErrorDialog(this, "تعذر المسح", e);
                            }
                        });
                    }
                }))
                .setNegativeButton("إلغاء", null)
                .show();
    }

    private void loadEntriesAsync() {
        UiUtils.runInBackground(() -> {
            try {
                List<SavedEntry> rows = DatabaseManager.getInstance(this).fetchEntries();
                UiUtils.runOnMain(() -> {
                    if (UiUtils.isActivityAlive(this) && binding != null) {
                        adapter.submitList(rows);
                        boolean empty = rows.isEmpty();
                        binding.tvEmptyEntries.setVisibility(empty ? View.VISIBLE : View.GONE);
                        binding.rvSavedEntries.setVisibility(empty ? View.GONE : View.VISIBLE);
                        binding.tvEntriesSummary.setText(
                                "عدد السجلات: " + rows.size() + " • عمليات التحديث: " + refreshCount
                        );
                    }
                });
            } catch (Throwable e) {
                AppMetrics.recordError("SavedRecordsActivity.load", e);
                UiUtils.runOnMain(() -> {
                    if (UiUtils.isActivityAlive(this)) {
                        UiUtils.showErrorDialog(this, "تعذر قراءة السجلات", e);
                    }
                });
            }
        });
    }
}
