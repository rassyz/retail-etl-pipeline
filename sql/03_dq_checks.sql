CREATE SCHEMA IF NOT EXISTS dq;

CREATE TABLE IF NOT EXISTS dq.hasil_cek (
    id              INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    dijalankan_pada TIMESTAMPTZ NOT NULL DEFAULT now(),
    nama_cek        TEXT NOT NULL,
    aktual          BIGINT,
    harapan         BIGINT,
    status          TEXT NOT NULL,   -- LULUS / GAGAL
    keterangan      TEXT
);

INSERT INTO dq.hasil_cek (nama_cek, aktual, harapan, status, keterangan)
WITH angka AS (
    SELECT
        (SELECT COUNT(*) FROM staging.stg_pelanggan_pos)      AS stg_pos,
        (SELECT COUNT(*) FROM staging.stg_pelanggan_online)   AS stg_onl,
        (SELECT COUNT(*) FROM staging.stg_transaksi)          AS stg_trx,
        (SELECT COUNT(*) FROM staging.stg_produk)             AS stg_prd,
        (SELECT COUNT(*) FROM clean.pelanggan_sumber)         AS src_pelanggan,
        (SELECT COUNT(DISTINCT dedup_key) FROM clean.pelanggan_sumber) AS orang_unik,
        (SELECT COUNT(*) FROM clean.pelanggan)                AS clean_pelanggan,
        (SELECT COUNT(*) FROM clean.pelanggan_map)            AS map_baris,
        (SELECT COUNT(*) FROM clean.transaksi)                AS clean_trx,
        (SELECT COUNT(DISTINCT id_transaksi) FROM staging.stg_transaksi) AS trx_unik,
        (SELECT COUNT(*) FROM clean.transaksi WHERE is_orphan_pelanggan) AS orphan_pel,
        (SELECT COUNT(*) FROM clean.transaksi WHERE is_orphan_produk)    AS orphan_prd,
        (SELECT COUNT(*) FROM warehouse.fact_transaksi)       AS fact_baris,
        (SELECT COUNT(*) FROM warehouse.fact_transaksi WHERE harga_satuan IS NULL) AS fact_harga_null,
        (SELECT COUNT(*) FROM clean.transaksi t
           JOIN clean.produk p ON p.id_produk = t.id_produk
          WHERE NOT t.is_orphan_pelanggan AND NOT t.is_orphan_produk
            AND t.harga_satuan IS NULL AND p.harga IS NULL)   AS harga_null_terjelaskan
)
SELECT nama_cek, aktual, harapan,
       CASE WHEN aktual = harapan THEN 'LULUS' ELSE 'GAGAL' END,
       keterangan
FROM angka, LATERAL (VALUES
    ('staging: total baris pelanggan masuk',
        stg_pos + stg_onl, 113,
        '60 baris POS + 53 baris Online sesuai file sumber'),
    ('staging: total baris transaksi masuk',
        stg_trx, 337,
        'sesuai file sumber transaksi.csv'),
    ('transform: semua baris pelanggan terpetakan ke record kanonik',
        map_baris, src_pelanggan,
        'pelanggan_map harus sama banyak dengan pelanggan_sumber'),
    ('transform: dedup pelanggan tepat (tidak kurang, tidak lebih)',
        clean_pelanggan, orang_unik,
        'jumlah pelanggan bersih = jumlah dedup_key unik'),
    ('transform: tidak ada email ganda di pelanggan bersih',
        (SELECT COUNT(*) FROM (
            SELECT email FROM clean.pelanggan
            WHERE email IS NOT NULL GROUP BY email HAVING COUNT(*) > 1) g),
        0, 'email non-kosong harus unik per pelanggan'),
    ('transform: rekonsiliasi transaksi (staging - duplikat = clean)',
        clean_trx, trx_unik,
        'yang hilang dari staging hanya baris duplikat persis'),
    ('transform: orphan pelanggan tercatat',
        orphan_pel, 8,
        'transaksi yang pelanggannya tidak ada di master mana pun'),
    ('transform: orphan produk tercatat',
        orphan_prd, 3,
        'transaksi yang produknya tidak ada di master'),
    ('warehouse: fact = clean - orphan',
        fact_baris, clean_trx - orphan_pel - orphan_prd,
        'fact hanya berisi transaksi valid; orphan dibuang secara eksplisit'),
    ('warehouse: harga NULL di fact semuanya terjelaskan',
        fact_harga_null, harga_null_terjelaskan,
        'harga boleh NULL hanya bila harga master produknya juga kosong'),
    ('warehouse: tidak ada fact tanpa dimensi',
        (SELECT COUNT(*) FROM warehouse.fact_transaksi f
          LEFT JOIN warehouse.dim_pelanggan dp ON dp.pelanggan_key = f.pelanggan_key
          LEFT JOIN warehouse.dim_produk    dr ON dr.produk_key    = f.produk_key
          LEFT JOIN warehouse.dim_waktu     dw ON dw.waktu_key     = f.waktu_key
          WHERE dp.pelanggan_key IS NULL OR dr.produk_key IS NULL OR dw.waktu_key IS NULL),
        0, 'semua kunci fact harus ketemu dimensinya'),
    ('warehouse: status transaksi terstandar',
        (SELECT COUNT(*) FROM clean.transaksi WHERE status NOT IN ('SELESAI', 'BATAL')),
        0, 'status hanya boleh SELESAI atau BATAL')
) AS cek(nama_cek, aktual, harapan, keterangan);

-- Hasil run terakhir
SELECT nama_cek, aktual, harapan, status
FROM dq.hasil_cek
WHERE dijalankan_pada = (SELECT MAX(dijalankan_pada) FROM dq.hasil_cek)
ORDER BY id;
