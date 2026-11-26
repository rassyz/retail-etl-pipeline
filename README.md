# Retail ETL Pipeline — Dari 3 Sistem Kotor ke Warehouse Star Schema

Pipeline ETL end-to-end yang menyatukan data retail dari beberapa sistem
sumber yang formatnya berbeda dan kotor (duplikat, format tanggal dan nomor
HP tidak konsisten, nilai kosong, transaksi yatim) menjadi satu **data
warehouse star schema** yang bersih, terverifikasi kualitasnya, dan siap
dianalisis.

Dibangun dengan **Python + SQL + PostgreSQL (Docker)** — transformasi
sepenuhnya ditulis dalam SQL, dan kualitas data diperiksa secara otomatis
di dalam pipeline, bukan secara manual.

## Arsitektur

```mermaid
flowchart LR
    subgraph Sumber["Sistem Sumber (CSV)"]
        A1["pelanggan_pos.csv<br/>60 baris"]
        A2["pelanggan_online.csv<br/>53 baris"]
        A3["produk.csv<br/>27 baris"]
        A4["transaksi.csv<br/>337 baris"]
    end
    subgraph Staging["Staging — PostgreSQL"]
        B["Skema staging<br/>cermin persis sumber<br/>(semua TEXT, tanpa ubahan)"]
    end
    subgraph Clean["Transform — SQL"]
        C["Skema clean<br/>standardisasi format,<br/>dedup antar sistem,<br/>orphan ditandai"]
    end
    subgraph Warehouse["Warehouse — Star Schema"]
        D["fact_transaksi (320)<br/>dim_pelanggan (85)<br/>dim_produk (25)<br/>dim_waktu (360)"]
    end
    subgraph DQ["Data Quality"]
        E["12 pemeriksaan otomatis<br/>tercatat di dq.hasil_cek"]
    end
    A1 --> B
    A2 --> B
    A3 --> B
    A4 --> B
    B --> C
    C --> D
    D --> E
```

Star schema hasil akhir:

```
              dim_pelanggan (85)
                    │
dim_waktu (360) ── fact_transaksi (320) ── dim_produk (25)
```

## Masalah di Data Sumber (Disimulasikan Secara Terukur)

Data sumber dihasilkan oleh `scripts/generate_source_data.py`
(deterministik, seed tetap) dengan kekacauan yang sengaja ditanam dan
jumlahnya diketahui persis, agar hasil pipeline dapat diverifikasi:

| Masalah | Jumlah |
|---|---|
| Orang yang sama tercatat di 2 sistem (POS & Online) | 25 orang |
| Duplikat di dalam satu sistem | 3 pelanggan, 2 produk, 6 transaksi |
| Format tanggal berbeda (`DD/MM/YYYY` vs ISO) | di semua file |
| Format nomor HP berbeda (`08...` vs `+62...`) | pelanggan Online |
| Email / HP / harga kosong | 4 / 2 / 14 nilai |
| Transaksi yatim (pelanggan / produk tidak ada di master) | 8 / 3 baris |

## Tahapan Pipeline

1. **Extract & Load** (`scripts/extract_load.py`) — CSV dimuat apa adanya
   ke skema `staging`. Semua kolom TEXT, sel kosong menjadi NULL. Idempotent.
2. **Transform** (`sql/01_transform.sql`) — standardisasi (nama, HP ke format
   `08...`, tanggal ke DATE, status ke `SELESAI`/`BATAL`), dedup pelanggan
   antar sistem dengan kunci email/HP dan pemilihan record kanonik
   (`ROW_NUMBER()`), pemetaan id sumber → id bersih (`pelanggan_map`),
   transaksi disambung ulang. Baris yatim **ditandai**, tidak dibuang diam-diam.
3. **Warehouse** (`sql/02_warehouse.sql`) — star schema dengan surrogate key
   dan foreign key: `fact_transaksi` + `dim_pelanggan`, `dim_produk`,
   `dim_waktu` (dibangkitkan sebagai kalender). Baris yatim tidak masuk fact.
4. **Data Quality** (`sql/03_dq_checks.sql`) — 12 pemeriksaan otomatis,
   hasilnya disimpan permanen ke `dq.hasil_cek` (riwayat per run).

## Keputusan & Aturan Bisnis yang Ditanam

- **Record kanonik pelanggan:** bila satu orang muncul beberapa kali, yang
  menang adalah record paling lengkap → prioritas sistem POS → terdaftar
  paling awal. Hasil: 113 baris sumber menjadi **85 pelanggan unik**.
- **Orphan tidak dibuang diam-diam:** ditandai di lapisan clean, dikeluarkan
  dari fact secara eksplisit, dan jumlahnya diverifikasi oleh DQ check.
- **Harga transaksi kosong** diisi dari harga master produk; bila harga
  master juga kosong, dibiarkan NULL (tidak dikarang). Dari 10 harga kosong,
  9 terisi dan 1 tetap NULL — terjelaskan oleh DQ check.

## Hasil Data Quality (Run Terverifikasi)

12/12 pemeriksaan **LULUS**, antara lain:

| Pemeriksaan | Aktual | Harapan |
|---|---|---|
| Total baris pelanggan masuk staging | 113 | 113 |
| Dedup pelanggan tepat | 85 | 85 |
| Email ganda di pelanggan bersih | 0 | 0 |
| Rekonsiliasi transaksi (staging − duplikat = clean) | 331 | 331 |
| Orphan pelanggan / produk tercatat | 8 / 3 | 8 / 3 |
| Fact = clean − orphan | 320 | 320 |
| Harga NULL di fact yang terjelaskan | 1 | 1 |
| Fact tanpa dimensi | 0 | 0 |

Ketahanan pipeline juga diuji secara negatif: menghapus satu baris
pelanggan dari sumber membuat 2 pemeriksaan GAGAL (total staging berubah
dan jumlah orphan melonjak karena transaksi milik pelanggan tersebut
menjadi yatim), dan runner berhenti dengan exit code 1.

## Cara Menjalankan

Prasyarat: Docker dan Python 3.11+.

```bash
docker compose up -d                 # nyalakan PostgreSQL (port 5433)
pip install -r requirements.txt

python scripts/run_pipeline.py       # jalankan seluruh pipeline + DQ checks
```

Atau tahap per tahap:

```bash
python scripts/extract_load.py
psql -h localhost -p 5433 -U etl -d retail_dw -f sql/01_transform.sql
psql -h localhost -p 5433 -U etl -d retail_dw -f sql/02_warehouse.sql
psql -h localhost -p 5433 -U etl -d retail_dw -f sql/03_dq_checks.sql
```

Seluruh tahap bersifat idempotent — aman dijalankan berulang kali.
Log setiap run tercatat di `logs/pipeline.log`.

## Contoh Analisis di Atas Warehouse

Lihat `sql/04_contoh_analisis.sql`. Berkat star schema, pertanyaan bisnis
umum cukup dijawab dengan 1–2 JOIN pendek. Contoh hasil — omzet per
kategori (transaksi selesai):

| Kategori | Omzet |
|---|---|
| Makanan | Rp8.691.600 |
| Minuman | Rp4.186.500 |
| Kebutuhan Rumah | Rp3.423.500 |
| Perawatan | Rp2.505.900 |
| Snack | Rp2.250.200 |

## Struktur Proyek

```
retail-etl-pipeline/
├── data/source/          # 4 file CSV sumber (hasil generator)
├── scripts/
│   ├── generate_source_data.py   # generator data sumber (deterministik)
│   ├── extract_load.py           # Tahap 1: CSV -> staging
│   └── run_pipeline.py           # runner end-to-end + log
├── sql/
│   ├── 01_transform.sql          # Tahap 2: staging -> clean
│   ├── 02_warehouse.sql          # Tahap 3: clean -> star schema
│   ├── 03_dq_checks.sql          # Tahap 4: 12 pemeriksaan DQ tercatat
│   └── 04_contoh_analisis.sql    # contoh query analisis
├── docker-compose.yml            # PostgreSQL 16 (port host 5433)
├── requirements.txt
└── README.md
```

## Roadmap

- Membungkus runner menjadi DAG **Apache Airflow** (orkestrasi terjadwal,
  retry, dan backfill) — langkah-langkah pipeline sudah berbentuk task yang
  terpisah, tinggal diorkestrasi.
- Versi cloud di AWS (S3 sebagai data lake, Glue untuk transform, Athena
  untuk query) mengikuti kurikulum AWS Data Engineering.
