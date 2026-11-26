"""
Membaca 4 file CSV sumber dari data/source/ dan memuatnya APA ADANYA
ke schema `staging` di PostgreSQL. Semua kolom bertipe TEXT dan tidak
ada pembersihan sama sekali di tahap ini: staging adalah cermin persis
sumber (landing zone). Pembersihan terjadi di tahap Transform (SQL).
"""

import csv
import os
from pathlib import Path

import psycopg

ROOT = Path(__file__).resolve().parent.parent
SOURCE_DIR = ROOT / "data" / "source"


def muat_env():
    """Baca file .env di root proyek (bila ada) ke os.environ."""
    env_file = ROOT / ".env"
    if env_file.exists():
        for baris in env_file.read_text(encoding="utf-8").splitlines():
            baris = baris.strip()
            if baris and not baris.startswith("#") and "=" in baris:
                kunci, nilai = baris.split("=", 1)
                os.environ.setdefault(kunci.strip(), nilai.strip())


muat_env()

DB = {
    "host": os.getenv("DB_HOST", "localhost"),
    "port": os.getenv("DB_PORT", "5433"),
    "dbname": os.getenv("DB_NAME", "retail_dw"),
    "user": os.getenv("DB_USER", "etl"),
    "password": os.getenv("DB_PASSWORD", "p455w0rd"),
}

# file sumber -> (tabel staging, daftar kolom sesuai urutan CSV)
SUMBER = {
    "pelanggan_pos.csv": (
        "stg_pelanggan_pos",
        ["id_pelanggan", "nama", "email", "no_hp", "tgl_daftar", "kota"],
    ),
    "pelanggan_online.csv": (
        "stg_pelanggan_online",
        ["id_pelanggan", "nama", "email", "no_hp", "tgl_daftar", "kota"],
    ),
    "produk.csv": (
        "stg_produk",
        ["id_produk", "nama_produk", "kategori", "harga"],
    ),
    "transaksi.csv": (
        "stg_transaksi",
        ["id_transaksi", "id_pelanggan", "id_produk", "tanggal",
         "jumlah", "harga_satuan", "status"],
    ),
}


def main():
    with psycopg.connect(**DB) as conn:
        with conn.cursor() as cur:
            cur.execute("CREATE SCHEMA IF NOT EXISTS staging")

            for nama_file, (tabel, kolom) in SUMBER.items():
                definisi = ", ".join(f"{k} TEXT" for k in kolom)
                cur.execute(
                    f"CREATE TABLE IF NOT EXISTS staging.{tabel} "
                    f"({definisi}, loaded_at TIMESTAMPTZ DEFAULT now())"
                )
                cur.execute(f"TRUNCATE staging.{tabel}")

                path = SOURCE_DIR / nama_file
                with open(path, newline="", encoding="utf-8") as f:
                    reader = csv.reader(f)
                    header = next(reader)
                    assert header == kolom, f"Header {nama_file} tidak cocok: {header}"
                    with cur.copy(
                        f"COPY staging.{tabel} ({', '.join(kolom)}) FROM STDIN"
                    ) as copy:
                        for baris in reader:
                            # sel kosong -> NULL, sisanya persis seperti di file
                            copy.write_row(
                                [sel if sel != "" else None for sel in baris]
                            )

                cur.execute(f"SELECT COUNT(*) FROM staging.{tabel}")
                jumlah = cur.fetchone()[0]
                print(f"[OK] staging.{tabel:<20} {jumlah:>4} baris  <- {nama_file}")

        conn.commit()
    print("\nExtract & Load selesai. Data mentah sudah mendarat di schema staging.")


if __name__ == "__main__":
    main()
