CREATE SCHEMA IF NOT EXISTS clean;

-- ---------------------------------------------------------------------
-- Langkah 3.1 — Pelanggan: gabung 2 sistem + standardisasi format
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean.pelanggan_sumber;
CREATE TABLE clean.pelanggan_sumber AS
SELECT 'POS' AS sumber, * FROM (
    SELECT
        id_pelanggan,
        INITCAP(TRIM(nama))                                   AS nama,
        LOWER(TRIM(email))                                    AS email,
        CASE
            WHEN regexp_replace(no_hp, '\D', '', 'g') LIKE '62%'
                THEN '0' || substr(regexp_replace(no_hp, '\D', '', 'g'), 3)
            WHEN regexp_replace(no_hp, '\D', '', 'g') LIKE '8%'
                THEN '0' || regexp_replace(no_hp, '\D', '', 'g')
            ELSE NULLIF(regexp_replace(no_hp, '\D', '', 'g'), '')
        END                                                   AS no_hp,
        TO_DATE(tgl_daftar, 'DD/MM/YYYY')                     AS tgl_daftar,
        INITCAP(TRIM(kota))                                   AS kota
    FROM staging.stg_pelanggan_pos
) pos
UNION ALL
SELECT 'ONLINE' AS sumber, * FROM (
    SELECT
        id_pelanggan,
        INITCAP(TRIM(nama))                                   AS nama,
        LOWER(TRIM(email))                                    AS email,
        CASE
            WHEN regexp_replace(no_hp, '\D', '', 'g') LIKE '62%'
                THEN '0' || substr(regexp_replace(no_hp, '\D', '', 'g'), 3)
            WHEN regexp_replace(no_hp, '\D', '', 'g') LIKE '8%'
                THEN '0' || regexp_replace(no_hp, '\D', '', 'g')
            ELSE NULLIF(regexp_replace(no_hp, '\D', '', 'g'), '')
        END                                                   AS no_hp,
        tgl_daftar::DATE                                      AS tgl_daftar,
        INITCAP(TRIM(kota))                                   AS kota
    FROM staging.stg_pelanggan_online
) online;

-- Kunci dedup: email bila ada; bila email kosong pakai nomor HP;
-- bila dua-duanya kosong pakai id sumber (baris dianggap orang unik).
ALTER TABLE clean.pelanggan_sumber
    ADD COLUMN dedup_key TEXT;
UPDATE clean.pelanggan_sumber
SET dedup_key = COALESCE(email, no_hp, sumber || ':' || id_pelanggan);

-- ---------------------------------------------------------------------
-- Langkah 3.2 — Pelanggan: pilih SATU record kanonik per orang
-- Aturan menang: data paling lengkap -> prioritas POS -> terdaftar
-- paling awal. Semua baris sumber tetap dipetakan ke record kanonik
-- lewat tabel map (dipakai untuk menyambung ulang transaksi).
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean.pelanggan;
CREATE TABLE clean.pelanggan AS
WITH peringkat AS (
    SELECT *,
           (email IS NOT NULL)::INT + (no_hp IS NOT NULL)::INT
             + (kota IS NOT NULL)::INT                        AS skor_lengkap,
           ROW_NUMBER() OVER (
               PARTITION BY dedup_key
               ORDER BY (email IS NOT NULL)::INT + (no_hp IS NOT NULL)::INT
                          + (kota IS NOT NULL)::INT DESC,
                        CASE WHEN sumber = 'POS' THEN 0 ELSE 1 END,
                        tgl_daftar ASC
           )                                                  AS rn
    FROM clean.pelanggan_sumber
),
kanonik AS (
    SELECT * FROM peringkat WHERE rn = 1
)
SELECT
    'CUST-' || LPAD(ROW_NUMBER() OVER (ORDER BY dedup_key)::TEXT, 3, '0')
                                                              AS id_pelanggan,
    nama, email, no_hp, tgl_daftar, kota, dedup_key
FROM kanonik;

DROP TABLE IF EXISTS clean.pelanggan_map;
CREATE TABLE clean.pelanggan_map AS
SELECT
    s.sumber,
    s.id_pelanggan        AS id_sumber,
    p.id_pelanggan        AS id_pelanggan_bersih
FROM clean.pelanggan_sumber s
JOIN clean.pelanggan p ON p.dedup_key = s.dedup_key;

-- ---------------------------------------------------------------------
-- Langkah 3.3 — Produk: dedup per id + standardisasi kategori
-- Harga yang kosong DIBIARKAN NULL di lapisan clean (jujur terhadap
-- sumber); penanganannya diputuskan di lapisan warehouse & dicatat DQ.
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean.produk;
CREATE TABLE clean.produk AS
SELECT DISTINCT ON (id_produk)
    id_produk,
    TRIM(nama_produk)          AS nama_produk,
    INITCAP(TRIM(kategori))    AS kategori,
    NULLIF(harga, '')::NUMERIC AS harga
FROM staging.stg_produk
ORDER BY id_produk, harga DESC NULLS LAST;

-- ---------------------------------------------------------------------
-- Langkah 3.4 — Transaksi: dedup, konversi tipe, sambung ulang
-- pelanggan lewat tabel map. Baris yatim (orphan) TIDAK dibuang di
-- sini — diberi tanda, supaya jumlahnya tercatat dan keputusan
-- membuangnya terjadi secara eksplisit di lapisan warehouse.
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS clean.transaksi;
CREATE TABLE clean.transaksi AS
WITH dedup AS (
    SELECT DISTINCT ON (id_transaksi)
        id_transaksi, id_pelanggan, id_produk, tanggal,
        jumlah, harga_satuan, status
    FROM staging.stg_transaksi
    ORDER BY id_transaksi
)
SELECT
    d.id_transaksi,
    m.id_pelanggan_bersih,
    d.id_produk,
    CASE WHEN d.tanggal LIKE '%/%'
         THEN TO_DATE(d.tanggal, 'DD/MM/YYYY')
         ELSE d.tanggal::DATE
    END                                       AS tanggal,
    d.jumlah::INT                             AS jumlah,
    NULLIF(d.harga_satuan, '')::NUMERIC       AS harga_satuan,
    UPPER(TRIM(d.status))                     AS status,
    (m.id_pelanggan_bersih IS NULL)           AS is_orphan_pelanggan,
    (p.id_produk IS NULL)                     AS is_orphan_produk
FROM dedup d
LEFT JOIN clean.pelanggan_map m
       ON m.id_sumber = d.id_pelanggan
LEFT JOIN clean.produk p
       ON p.id_produk = d.id_produk;

-- Ringkasan hasil transform (cek cepat sebelum lanjut ke warehouse)
SELECT 'clean.pelanggan'  AS tabel, COUNT(*) AS baris FROM clean.pelanggan
UNION ALL
SELECT 'clean.pelanggan_map', COUNT(*) FROM clean.pelanggan_map
UNION ALL
SELECT 'clean.produk', COUNT(*) FROM clean.produk
UNION ALL
SELECT 'clean.transaksi', COUNT(*) FROM clean.transaksi
UNION ALL
SELECT '  orphan pelanggan', COUNT(*) FROM clean.transaksi WHERE is_orphan_pelanggan
UNION ALL
SELECT '  orphan produk', COUNT(*) FROM clean.transaksi WHERE is_orphan_produk;
