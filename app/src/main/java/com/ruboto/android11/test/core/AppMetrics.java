package com.ruboto.android11.test.core;

import android.os.SystemClock;

import java.util.Locale;

/**
 * Thread-safe lightweight runtime metrics tracker for startup, SQLite latency,
 * and last success/error visibility in DiagnosticsActivity.
 */
public final class AppMetrics {

    private static final Object LOCK = new Object();

    private static long appStartMs = -1L;
    private static Double firstScreenMs = null;
    private static Double dbInitMs = null;
    private static boolean dbReady = false;
    private static Double lastReadMs = null;
    private static Double lastWriteMs = null;
    private static String lastSuccess = null;
    private static String lastError = null;

    private AppMetrics() {
    }

    public static long monotonicMs() {
        try {
            return SystemClock.elapsedRealtime();
        } catch (Throwable ignored) {
            return System.nanoTime() / 1_000_000L;
        }
    }

    public static void markAppStartIfUnset() {
        synchronized (LOCK) {
            if (appStartMs < 0L) {
                appStartMs = monotonicMs();
            }
        }
    }

    public static void markFirstScreenReady(double elapsedMs) {
        synchronized (LOCK) {
            firstScreenMs = Math.max(0.0, elapsedMs);
        }
    }

    public static void recordDbInit(double elapsedMs, boolean ready) {
        synchronized (LOCK) {
            dbInitMs = Math.max(0.0, elapsedMs);
            dbReady = ready;
        }
    }

    public static void recordSqliteRead(double elapsedMs) {
        synchronized (LOCK) {
            lastReadMs = Math.max(0.0, elapsedMs);
        }
    }

    public static void recordSqliteWrite(double elapsedMs) {
        synchronized (LOCK) {
            lastWriteMs = Math.max(0.0, elapsedMs);
        }
    }

    public static void recordSuccess(String message) {
        if (message == null) {
            return;
        }
        synchronized (LOCK) {
            lastSuccess = message.trim();
        }
    }

    public static void recordError(String source, Throwable error) {
        String detail;
        if (error == null) {
            detail = "خطأ غير معروف";
        } else {
            String msg = error.getMessage();
            detail = error.getClass().getSimpleName() + (msg == null || msg.trim().isEmpty() ? "" : ": " + msg.trim());
        }
        synchronized (LOCK) {
            lastError = source + " — " + detail;
        }
    }

    public static Snapshot snapshot() {
        synchronized (LOCK) {
            return new Snapshot(
                    appStartMs,
                    firstScreenMs,
                    dbInitMs,
                    dbReady,
                    lastReadMs,
                    lastWriteMs,
                    lastSuccess,
                    lastError
            );
        }
    }

    public static String formatMs(Double value) {
        if (value == null) {
            return "غير مقاس بعد";
        }
        return String.format(Locale.US, "%.1f ms", value);
    }

    public static void resetForTest() {
        synchronized (LOCK) {
            appStartMs = -1L;
            firstScreenMs = null;
            dbInitMs = null;
            dbReady = false;
            lastReadMs = null;
            lastWriteMs = null;
            lastSuccess = null;
            lastError = null;
        }
    }

    public static final class Snapshot {
        public final long appStartMs;
        public final Double firstScreenMs;
        public final Double dbInitMs;
        public final boolean dbReady;
        public final Double lastReadMs;
        public final Double lastWriteMs;
        public final String lastSuccess;
        public final String lastError;

        Snapshot(
                long appStartMs,
                Double firstScreenMs,
                Double dbInitMs,
                boolean dbReady,
                Double lastReadMs,
                Double lastWriteMs,
                String lastSuccess,
                String lastError
        ) {
            this.appStartMs = appStartMs;
            this.firstScreenMs = firstScreenMs;
            this.dbInitMs = dbInitMs;
            this.dbReady = dbReady;
            this.lastReadMs = lastReadMs;
            this.lastWriteMs = lastWriteMs;
            this.lastSuccess = lastSuccess;
            this.lastError = lastError;
        }
    }
}
