package com.ruboto.android11.test.ui;

import android.view.LayoutInflater;
import android.view.View;
import android.view.ViewGroup;

import androidx.annotation.NonNull;
import androidx.recyclerview.widget.RecyclerView;

import com.ruboto.android11.test.data.Models.DisplayRow;
import com.ruboto.android11.test.databinding.ItemRecordRowBinding;

import java.util.ArrayList;
import java.util.List;

/**
 * RecyclerView adapter displaying SQLite items, customers, suppliers, and expenses.
 */
public final class RecordsAdapter extends RecyclerView.Adapter<RecordsAdapter.ViewHolder> {

    public interface OnRowClickListener {
        void onRowClick(DisplayRow row);
    }

    private final List<DisplayRow> rows = new ArrayList<>();
    private final OnRowClickListener listener;

    public RecordsAdapter(OnRowClickListener listener) {
        this.listener = listener;
    }

    public void submitList(List<DisplayRow> newRows) {
        rows.clear();
        if (newRows != null) {
            rows.addAll(newRows);
        }
        notifyDataSetChanged();
    }

    @NonNull
    @Override
    public ViewHolder onCreateViewHolder(@NonNull ViewGroup parent, int viewType) {
        ItemRecordRowBinding binding = ItemRecordRowBinding.inflate(
                LayoutInflater.from(parent.getContext()),
                parent,
                false
        );
        return new ViewHolder(binding);
    }

    @Override
    public void onBindViewHolder(@NonNull ViewHolder holder, int position) {
        DisplayRow row = rows.get(position);
        holder.binding.tvRowTitle.setText(row.title);
        if (row.subtitle == null || row.subtitle.trim().isEmpty()) {
            holder.binding.tvRowSubtitle.setVisibility(View.GONE);
        } else {
            holder.binding.tvRowSubtitle.setVisibility(View.VISIBLE);
            holder.binding.tvRowSubtitle.setText(row.subtitle);
        }
        if (row.badge == null || row.badge.trim().isEmpty()) {
            holder.binding.tvRowBadge.setVisibility(View.GONE);
        } else {
            holder.binding.tvRowBadge.setVisibility(View.VISIBLE);
            holder.binding.tvRowBadge.setText(row.badge);
        }
        holder.binding.getRoot().setOnClickListener(v -> {
            if (listener != null) {
                listener.onRowClick(row);
            }
        });
    }

    @Override
    public int getItemCount() {
        return rows.size();
    }

    static final class ViewHolder extends RecyclerView.ViewHolder {
        final ItemRecordRowBinding binding;

        ViewHolder(ItemRecordRowBinding binding) {
            super(binding.getRoot());
            this.binding = binding;
        }
    }
}
