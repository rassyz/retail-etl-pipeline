-- =====================================================================
-- Contoh analisis di atas warehouse (star schema)
-- Bukti bahwa hasil pipeline siap dipakai: pertanyaan bisnis umum
-- cukup dijawab dengan 1-2 JOIN pendek.
-- =====================================================================

-- 1. Omzet per kategori produk (transaksi SELESAI saja)
SELECT
    p.kategori,
    COUNT(*) AS jumlah_transaksi,
    SUM(f.total_harga) AS omzet
FROM warehouse.fact_transaksi f
JOIN warehouse.dim_produk p ON p.produk_key = f.produk_key
WHERE f.status = 'SELESAI'
GROUP BY p.kategori
ORDER BY omzet DESC;

-- 2. Omzet per bulan (memakai dimensi waktu)
SELECT
    w.tahun,
    w.bulan,
    w.nama_bulan,
    SUM(f.total_harga)  AS omzet
FROM warehouse.fact_transaksi f
JOIN warehouse.dim_waktu w ON w.waktu_key = f.waktu_key
WHERE f.status = 'SELESAI'
GROUP BY w.tahun, w.bulan, w.nama_bulan
ORDER BY w.tahun, w.bulan;

-- 3. Sepuluh pelanggan dengan belanja terbesar
SELECT
    pl.nama,
    pl.kota,
    COUNT(*)            AS jumlah_transaksi,
    SUM(f.total_harga)  AS total_belanja
FROM warehouse.fact_transaksi f
JOIN warehouse.dim_pelanggan pl ON pl.pelanggan_key = f.pelanggan_key
WHERE f.status = 'SELESAI'
GROUP BY pl.nama, pl.kota
ORDER BY total_belanja DESC
LIMIT 10;

-- 4. Rata-rata nilai transaksi: akhir pekan vs hari kerja
SELECT
    w.is_akhir_pekan,
    COUNT(*)             AS jumlah_transaksi,
    AVG(f.total_harga)   AS rata_rata_transaksi
FROM warehouse.fact_transaksi f
JOIN warehouse.dim_waktu w ON w.waktu_key = f.waktu_key
WHERE f.status = 'SELESAI'
GROUP BY w.is_akhir_pekan;
