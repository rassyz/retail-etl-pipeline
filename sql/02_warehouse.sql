CREATE SCHEMA IF NOT EXISTS warehouse;

DROP TABLE IF EXISTS warehouse.fact_transaksi;
DROP TABLE IF EXISTS warehouse.dim_pelanggan;
DROP TABLE IF EXISTS warehouse.dim_produk;
DROP TABLE IF EXISTS warehouse.dim_waktu;

-- ---------------------------------------------------------------------
-- Dimensi pelanggan — satu baris per pelanggan kanonik (85)
-- ---------------------------------------------------------------------
CREATE TABLE warehouse.dim_pelanggan (
    pelanggan_key   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_pelanggan    TEXT UNIQUE NOT NULL,   -- kunci natural: CUST-xxx
    nama            TEXT NOT NULL,
    email           TEXT,
    no_hp           TEXT,
    kota            TEXT,
    tgl_daftar      DATE
);

INSERT INTO warehouse.dim_pelanggan (id_pelanggan, nama, email, no_hp, kota, tgl_daftar)
SELECT id_pelanggan, nama, email, no_hp, kota, tgl_daftar
FROM clean.pelanggan
ORDER BY id_pelanggan;

-- ---------------------------------------------------------------------
-- Dimensi produk — satu baris per produk (25)
-- Kategori tinggal DI DALAM dimensi ini (denormalisasi, ciri khas
-- star schema) — bukan tabel terpisah.
-- Harga boleh NULL untuk 3 produk yang memang kosong dari sumbernya.
-- ---------------------------------------------------------------------
CREATE TABLE warehouse.dim_produk (
    produk_key      INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_produk       TEXT UNIQUE NOT NULL,   -- kunci natural: PRD-xx
    nama_produk     TEXT NOT NULL,
    kategori        TEXT,
    harga           NUMERIC
);

INSERT INTO warehouse.dim_produk (id_produk, nama_produk, kategori, harga)
SELECT id_produk, nama_produk, kategori, harga
FROM clean.produk
ORDER BY id_produk;

-- ---------------------------------------------------------------------
-- Dimensi waktu — DIBANGKITKAN sebagai kalender (tidak ada di sumber),
-- mencakup rentang tanggal transaksi yang ada di clean.transaksi.
-- waktu_key memakai format pintar YYYYMMDD.
-- ---------------------------------------------------------------------
CREATE TABLE warehouse.dim_waktu (
    waktu_key       INT PRIMARY KEY,        -- YYYYMMDD
    tanggal         DATE UNIQUE NOT NULL,
    hari            INT  NOT NULL,          -- tanggal dalam bulan (1-31)
    nama_hari       TEXT NOT NULL,
    bulan           INT  NOT NULL,          -- 1-12
    nama_bulan      TEXT NOT NULL,
    kuartal         INT  NOT NULL,          -- 1-4
    tahun           INT  NOT NULL,
    is_akhir_pekan  BOOLEAN NOT NULL
);

INSERT INTO warehouse.dim_waktu
SELECT
    TO_CHAR(d, 'YYYYMMDD')::INT,
    d::DATE,
    EXTRACT(DAY   FROM d)::INT,
    TRIM(TO_CHAR(d, 'Day')),
    EXTRACT(MONTH FROM d)::INT,
    TRIM(TO_CHAR(d, 'Month')),
    EXTRACT(QUARTER FROM d)::INT,
    EXTRACT(YEAR  FROM d)::INT,
    EXTRACT(ISODOW FROM d) >= 6
FROM (
    SELECT generate_series(MIN(tanggal), MAX(tanggal), INTERVAL '1 day') AS d
    FROM clean.transaksi
) rentang;

-- ---------------------------------------------------------------------
-- Fact transaksi — satu baris per transaksi yang valid.
-- Baris yatim (orphan) SENGAJA tidak masuk fact: jumlahnya tercatat
-- di lapisan clean dan diverifikasi di DQ checks (Tahap 5).
--
-- Aturan bisnis harga: harga_satuan yang kosong di transaksi diisi
-- dari harga master produk (dim_produk). Bila harga master juga
-- kosong, total_harga dibiarkan NULL — tidak dikarang.
-- ---------------------------------------------------------------------
CREATE TABLE warehouse.fact_transaksi (
    transaksi_key   INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_transaksi    TEXT UNIQUE NOT NULL,   -- degenerate dimension
    pelanggan_key   INT NOT NULL REFERENCES warehouse.dim_pelanggan(pelanggan_key),
    produk_key      INT NOT NULL REFERENCES warehouse.dim_produk(produk_key),
    waktu_key       INT NOT NULL REFERENCES warehouse.dim_waktu(waktu_key),
    jumlah          INT NOT NULL,
    harga_satuan    NUMERIC,
    total_harga     NUMERIC,
    status          TEXT NOT NULL
);

INSERT INTO warehouse.fact_transaksi
    (id_transaksi, pelanggan_key, produk_key, waktu_key,
     jumlah, harga_satuan, total_harga, status)
SELECT
    t.id_transaksi,
    dp.pelanggan_key,
    dpr.produk_key,
    TO_CHAR(t.tanggal, 'YYYYMMDD')::INT,
    t.jumlah,
    COALESCE(t.harga_satuan, dpr.harga)             AS harga_satuan,
    t.jumlah * COALESCE(t.harga_satuan, dpr.harga)  AS total_harga,
    t.status
FROM clean.transaksi t
JOIN warehouse.dim_pelanggan dp ON dp.id_pelanggan = t.id_pelanggan_bersih
JOIN warehouse.dim_produk    dpr ON dpr.id_produk   = t.id_produk
WHERE NOT t.is_orphan_pelanggan
  AND NOT t.is_orphan_produk
ORDER BY t.tanggal, t.id_transaksi;

-- Ringkasan hasil warehouse
SELECT 'warehouse.dim_pelanggan'  AS tabel, COUNT(*) AS baris FROM warehouse.dim_pelanggan
UNION ALL
SELECT 'warehouse.dim_produk',     COUNT(*) FROM warehouse.dim_produk
UNION ALL
SELECT 'warehouse.dim_waktu',      COUNT(*) FROM warehouse.dim_waktu
UNION ALL
SELECT 'warehouse.fact_transaksi', COUNT(*) FROM warehouse.fact_transaksi;
