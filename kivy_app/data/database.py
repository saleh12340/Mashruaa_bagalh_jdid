"""Thread-safe SQLite connection manager with atomic transactions and backup/restore."""

import os
import shutil
import sqlite3
import threading
from contextlib import contextmanager
from datetime import datetime
from pathlib import Path
from typing import Dict, Iterator, List, Tuple

from kivy_app.data.schema import DB_NAME, REQUIRED_TABLES, SCHEMA_VERSION, apply_migrations


class Database:
    def __init__(self, db_path: str):
        self.db_path = str(db_path)
        self._lock = threading.RLock()
        parent = Path(self.db_path).parent
        parent.mkdir(parents=True, exist_ok=True)
        self._conn = self._open_connection(self.db_path)
        with self._lock:
            apply_migrations(self._conn)

    @staticmethod
    def default_path(app_data_dir: str) -> str:
        return os.path.join(app_data_dir, DB_NAME)

    @staticmethod
    def _open_connection(path: str) -> sqlite3.Connection:
        conn = sqlite3.connect(path, timeout=30.0, isolation_level=None, check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA foreign_keys = ON")
        conn.execute("PRAGMA busy_timeout = 10000")
        try:
            conn.execute("PRAGMA journal_mode = WAL")
            conn.execute("PRAGMA synchronous = FULL")
        except sqlite3.DatabaseError:
            pass
        return conn

    @contextmanager
    def read(self) -> Iterator[sqlite3.Connection]:
        with self._lock:
            yield self._conn

    @contextmanager
    def transaction(self) -> Iterator[sqlite3.Connection]:
        """Run a multi-step financial or stock mutation inside BEGIN IMMEDIATE."""
        with self._lock:
            self._conn.execute("BEGIN IMMEDIATE")
            try:
                yield self._conn
                self._conn.execute("COMMIT")
            except Exception:
                self._conn.execute("ROLLBACK")
                raise

    def integrity_check(self) -> Dict[str, object]:
        with self._lock:
            qc = self._conn.execute("PRAGMA quick_check").fetchone()[0]
            version = self._conn.execute("PRAGMA user_version").fetchone()[0]
            fk_on = self._conn.execute("PRAGMA foreign_keys").fetchone()[0] == 1
            rows = self._conn.execute(
                "SELECT name FROM sqlite_master WHERE type = 'table'"
            ).fetchall()
            present = {r[0] for r in rows}
            missing = [t for t in REQUIRED_TABLES if t not in present]
            counts = {
                t: (self._conn.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0] if t in present else -1)
                for t in REQUIRED_TABLES
            }
            return {
                "ok": (str(qc).lower() == "ok") and (not missing) and (version >= SCHEMA_VERSION),
                "quick_check": str(qc),
                "schema_version": int(version),
                "foreign_keys_enabled": fk_on,
                "missing_tables": missing,
                "table_counts": counts,
                "db_path": self.db_path,
            }

    def backup_to_directory(self, backup_dir: str, prefix: str = "alizzi_backup") -> str:
        """Create a consistent SQLite online backup file verified with quick_check."""
        target_dir = Path(backup_dir)
        target_dir.mkdir(parents=True, exist_ok=True)
        stamp = datetime.now().strftime("%Y%m%d_%H%M%S_%f")
        backup_path = str(target_dir / f"{prefix}_{stamp}.db")
        with self._lock:
            dst = sqlite3.connect(backup_path)
            try:
                self._conn.backup(dst)
                dst.commit()
                qc = dst.execute("PRAGMA quick_check").fetchone()[0]
                if str(qc).lower() != "ok":
                    raise RuntimeError(f"فشل التحقق من النسخة الاحتياطية: {qc}")
            except Exception:
                dst.close()
                if os.path.exists(backup_path):
                    os.remove(backup_path)
                raise
            finally:
                try:
                    dst.close()
                except Exception:
                    pass
        return backup_path

    def list_backups(self, backup_dir: str) -> List[Tuple[str, int, str]]:
        target_dir = Path(backup_dir)
        if not target_dir.exists():
            return []
        files = sorted(target_dir.glob("*.db"), key=lambda p: p.stat().st_mtime, reverse=True)
        result = []
        for f in files:
            st = f.stat()
            modified = datetime.fromtimestamp(st.st_mtime).strftime("%Y-%m-%d %H:%M:%S")
            result.append((str(f), st.st_size, modified))
        return result

    def verify_backup_file(self, backup_path: str) -> Dict[str, object]:
        if not backup_path or not os.path.isfile(backup_path):
            raise ValueError("ملف النسخة الاحتياطية غير موجود")
        try:
            conn = sqlite3.connect(f"file:{backup_path}?mode=ro", uri=True)
            try:
                qc = conn.execute("PRAGMA quick_check").fetchone()[0]
                version = conn.execute("PRAGMA user_version").fetchone()[0]
                tables = {
                    r[0]
                    for r in conn.execute("SELECT name FROM sqlite_master WHERE type = 'table'").fetchall()
                }
            finally:
                conn.close()
        except sqlite3.DatabaseError as exc:
            raise ValueError("ملف النسخة الاحتياطية تالف أو غير صالح") from exc

        if str(qc).lower() != "ok":
            raise ValueError(f"فحص سلامة النسخة فشل: {qc}")
        core_required = {"items", "customers", "suppliers", "invoices", "settings"}
        missing = sorted(core_required - tables)
        if missing:
            raise ValueError(f"النسخة الاحتياطية ناقصة الجداول الأساسية: {', '.join(missing)}")
        return {"quick_check": str(qc), "schema_version": int(version), "table_count": len(tables)}

    def restore_from_file(self, backup_path: str, safety_backup_dir: str) -> str:
        """Safely restore SQLite DB after verifying backup and creating a rollback snapshot."""
        self.verify_backup_file(backup_path)
        safety_snapshot = self.backup_to_directory(safety_backup_dir, prefix="pre_restore")
        with self._lock:
            src = sqlite3.connect(f"file:{backup_path}?mode=ro", uri=True)
            try:
                src.backup(self._conn)
                self._conn.commit()
                # Re-run non-destructive migrations if restoring an older v1/v2 backup.
                apply_migrations(self._conn)
            except Exception:
                # Roll back to safety snapshot on any failure.
                try:
                    snap = sqlite3.connect(f"file:{safety_snapshot}?mode=ro", uri=True)
                    snap.backup(self._conn)
                    snap.close()
                    apply_migrations(self._conn)
                except Exception:
                    pass
                raise
            finally:
                src.close()
        return safety_snapshot

    def copy_file_for_export(self, dest_path: str) -> str:
        Path(dest_path).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(self.db_path, dest_path)
        return dest_path

    def close(self) -> None:
        with self._lock:
            try:
                self._conn.close()
            except Exception:
                pass
