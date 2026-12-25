package com.ruboto.android11.test.ui;

import android.view.LayoutInflater;
import android.view.ViewGroup;

import androidx.annotation.NonNull;
import androidx.recyclerview.widget.RecyclerView;

import com.ruboto.android11.test.data.Models.SavedEntry;
import com.ruboto.android11.test.databinding.ItemSavedEntryBinding;

import java.util.ArrayList;
import java.util.List;

/**
 * RecyclerView adapter for legacy test_entries records.
 */
public final class SavedEntriesAdapter extends RecyclerView.Adapter<SavedEntriesAdapter.ViewHolder> {

    private final List<SavedEntry> entries = new ArrayList<>();

    public void submitList(List<SavedEntry> newEntries) {
        entries.clear();
        if (newEntries != null) {
            entries.addAll(newEntries);
        }
        notifyDataSetChanged();
    }

    @NonNull
    @Override
    public ViewHolder onCreateViewHolder(@NonNull ViewGroup parent, int viewType) {
        ItemSavedEntryBinding binding = ItemSavedEntryBinding.inflate(
                LayoutInflater.from(parent.getContext()),
                parent,
                false
        );
        return new ViewHolder(binding);
    }

    @Override
    public void onBindViewHolder(@NonNull ViewHolder holder, int position) {
        SavedEntry entry = entries.get(position);
        holder.binding.tvEntryTitle.setText("#" + entry.id + " — " + entry.userName);
        holder.binding.tvEntryDate.setText("تاريخ الحفظ: " + entry.savedAt);
    }

    @Override
    public int getItemCount() {
        return entries.size();
    }

    static final class ViewHolder extends RecyclerView.ViewHolder {
        final ItemSavedEntryBinding binding;

        ViewHolder(ItemSavedEntryBinding binding) {
            super(binding.getRoot());
            this.binding = binding;
        }
    }
}
