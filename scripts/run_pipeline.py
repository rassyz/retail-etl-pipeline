"""
Menjalankan seluruh pipeline dengan SATU perintah:
    python scripts/run_pipeline.py

Urutan langkah
yang jalan berurutan dan berhenti bila langkah sebelumnya gagal):
    1. extract_load      CSV -> staging            (scripts/extract_load.py)
    2. transform         staging -> clean          (sql/01_transform.sql)
    3. warehouse         clean -> star schema      (sql/02_warehouse.sql)
    4. dq_checks         pemeriksaan kualitas data (sql/03_dq_checks.sql)
"""

import subprocess
import sys
import time
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOG_FILE = ROOT / "logs" / "pipeline.log"

sys.path.insert(0, str(Path(__file__).resolve().parent))
import extract_load  # memakai konfigurasi DB & .env yang sama

import psycopg


def catat(pesan):
    baris = f"[{datetime.now():%Y-%m-%d %H:%M:%S}] {pesan}"
    print(baris)
    LOG_FILE.parent.mkdir(parents=True, exist_ok=True)
    with open(LOG_FILE, "a", encoding="utf-8") as f:
        f.write(baris + "\n")


def jalankan_sql(nama_file):
    path = ROOT / "sql" / nama_file
    with psycopg.connect(**extract_load.DB) as conn:
        with conn.cursor() as cur:
            cur.execute(path.read_text(encoding="utf-8"))
        conn.commit()


def langkah(nama, fungsi):
    catat(f"MULAI   {nama}")
    t0 = time.time()
    try:
        fungsi()
    except Exception as e:
        catat(f"GAGAL   {nama}: {e}")
        raise
    catat(f"SELESAI {nama} ({time.time() - t0:.1f} detik)")


def cek_hasil_dq():
    with psycopg.connect(**extract_load.DB) as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT nama_cek, aktual, harapan, status
                FROM dq.hasil_cek
                WHERE dijalankan_pada = (SELECT MAX(dijalankan_pada) FROM dq.hasil_cek)
                ORDER BY id
                """
            )
            return cur.fetchall()


def main():
    catat("=== PIPELINE RETAIL ETL — MULAI ===")

    langkah("1/4 extract_load (CSV -> staging)",
            lambda: subprocess.run(
                [sys.executable, str(ROOT / "scripts" / "extract_load.py")],
                check=True, capture_output=True, text=True))
    langkah("2/4 transform (staging -> clean)",
            lambda: jalankan_sql("01_transform.sql"))
    langkah("3/4 warehouse (clean -> star schema)",
            lambda: jalankan_sql("02_warehouse.sql"))
    langkah("4/4 dq_checks (pemeriksaan kualitas data)",
            lambda: jalankan_sql("03_dq_checks.sql"))

    hasil = cek_hasil_dq()
    gagal = [h for h in hasil if h[3] == "GAGAL"]
    catat(f"DQ checks: {len(hasil) - len(gagal)}/{len(hasil)} LULUS")
    for nama_cek, aktual, harapan, status in hasil:
        catat(f"  [{status}] {nama_cek}: aktual={aktual}, harapan={harapan}")

    if gagal:
        catat("=== PIPELINE SELESAI DENGAN DQ GAGAL ===")
        sys.exit(1)
    catat("=== PIPELINE SELESAI — SEMUA LULUS ===")


if __name__ == "__main__":
    main()
