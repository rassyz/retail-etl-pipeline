import csv
import json
import random
from pathlib import Path

random.seed(42)

OUT = Path(__file__).resolve().parent.parent / "data" / "source"
OUT.mkdir(parents=True, exist_ok=True)

NAMA_DEPAN = ["Budi", "Siti", "Agus", "Dewi", "Rina", "Joko", "Sri", "Andi",
              "Fitri", "Bambang", "Ratna", "Eko", "Maya", "Dedi", "Lilis",
              "Hendra", "Yuni", "Rudi", "Ani", "Teguh", "Wulan", "Fajar",
              "Intan", "Bagus", "Rizky", "Putri", "Arief", "Sari", "Dian",
              "Ilham", "Nurul", "Galih", "Ayu", "Rahmat", "Dina", "Bayu",
              "Citra", "Fikri", "Lestari"]
NAMA_BELAKANG = ["Santoso", "Wijaya", "Saputra", "Nugroho", "Pratama",
                 "Kusuma", "Hidayat", "Nugraha", "Saputri", "Wulandari",
                 "Firmansyah", "Utami", "Ramadhan", "Putra", "Handayani",
                 "Setiawan", "Puspita", "Anggraini", "Maulana", "Safitri"]
KOTA = ["Jakarta", "Tangerang", "Bekasi", "Depok", "Bogor", "Bandung",
        "Surabaya", "Semarang", "Yogyakarta", "Medan"]


def bikin_orang(i):
    nama = f"{NAMA_DEPAN[i % len(NAMA_DEPAN)]} {NAMA_BELAKANG[(i * 7) % len(NAMA_BELAKANG)]}"
    email = nama.lower().replace(" ", ".") + f"{i}@gmail.com"
    hp = "08" + "".join(str(random.randint(0, 9)) for _ in range(10))
    return {"nama": nama, "email": email, "hp": hp,
            "kota": KOTA[i % len(KOTA)],
            "tgl": (random.randint(1, 28), random.randint(1, 12), random.choice([2023, 2024, 2025]))}


def kacaukan_nama(nama):
    gaya = random.choice(["upper", "lower", "spasi", "normal"])
    if gaya == "upper":
        return nama.upper()
    if gaya == "lower":
        return nama.lower()
    if gaya == "spasi":
        return "  " + nama + " "
    return nama


def tgl_dmy(t):
    return f"{t[0]:02d}/{t[1]:02d}/{t[2]}"


def tgl_iso(t):
    return f"{t[2]}-{t[1]:02d}-{t[0]:02d}"


orang = [bikin_orang(i) for i in range(85)]  # 85 orang unik (basis kebenaran)

# ---------- Sistem 1: POS (kasir toko) — 60 pelanggan ----------
pos_idx = list(range(60))
pos_rows = []
for n, i in enumerate(pos_idx, start=1):
    o = orang[i]
    pos_rows.append({
        "id_pelanggan": f"POS-{n:03d}",
        "nama": kacaukan_nama(o["nama"]),
        "email": o["email"],
        "no_hp": o["hp"],
        "tgl_daftar": tgl_dmy(o["tgl"]),
        "kota": kacaukan_nama(o["kota"]).strip().title() if random.random() < 0.3 else o["kota"].upper(),
    })

# ---------- Sistem 2: Online (e-commerce) — 50 baris ----------
# 25 orang pertama = orang yang SAMA dengan POS (tumpang tindih antar sistem)
online_rows = []
for n, i in enumerate(list(range(25)) + list(range(60, 85)), start=1):
    o = orang[i]
    online_rows.append({
        "id_pelanggan": f"ONL-{n:03d}",
        "nama": kacaukan_nama(o["nama"]),
        "email": o["email"],
        "no_hp": "+62" + o["hp"][1:],          # format HP berbeda dari POS
        "tgl_daftar": tgl_iso(o["tgl"]),        # format tanggal berbeda dari POS
        "kota": o["kota"],
    })
# duplikat DI DALAM sistem online: 3 email muncul 2x (nama sedikit beda)
dup_online = 0
for k in range(3):
    salinan = dict(online_rows[k])
    salinan["id_pelanggan"] = f"ONL-{51 + k:03d}"
    salinan["nama"] = salinan["nama"].upper()
    online_rows.append(salinan)
    dup_online += 1
# nilai kosong: 4 email kosong, 2 HP kosong
for k in range(4):
    online_rows[30 + k]["email"] = ""
for k in range(2):
    online_rows[40 + k]["no_hp"] = ""

# ---------- Master produk — 25 produk ----------
PRODUK = [
    ("Kopi Bubuk 200g", "Minuman", 28500), ("Teh Celup 25s", "Minuman", 9800),
    ("Susu UHT 1L", "Minuman", 18900), ("Air Mineral 600ml", "Minuman", 3500),
    ("Jus Jeruk 1L", "Minuman", 21500), ("Beras Premium 5kg", "Makanan", 68500),
    ("Mie Instan Goreng", "Makanan", 3200), ("Minyak Goreng 2L", "Makanan", 38900),
    ("Gula Pasir 1kg", "Makanan", 17500), ("Telur Ayam 1kg", "Makanan", 26900),
    ("Roti Tawar", "Makanan", 15800), ("Keripik Singkong", "Snack", 8500),
    ("Biskuit Coklat", "Snack", 11200), ("Kacang Almond 100g", "Snack", 24900),
    ("Permen Mint", "Snack", 5000), ("Sabun Mandi Cair", "Perawatan", 23400),
    ("Shampoo 340ml", "Perawatan", 31700), ("Pasta Gigi 225g", "Perawatan", 14900),
    ("Deterjen Bubuk 800g", "Kebutuhan Rumah", 19800),
    ("Pembersih Lantai 800ml", "Kebutuhan Rumah", 13600),
    ("Tisu Wajah 250s", "Kebutuhan Rumah", 12700),
    ("Sabun Cuci Piring 800ml", "Kebutuhan Rumah", 15400),
    ("Baterai AA 4pcs", "Kebutuhan Rumah", 22100),
    ("Kopi Saring 100g", "Minuman", 19800), ("Keju Slice 10s", "Makanan", 16900),
]
produk_rows = []
for n, (nama, kat, harga) in enumerate(PRODUK, start=1):
    kat_kotor = random.choice([kat, kat.lower(), kat.upper(), kat + " "])
    produk_rows.append({"id_produk": f"PRD-{n:02d}", "nama_produk": nama,
                        "kategori": kat_kotor, "harga": harga})
# 3 harga kosong
for k in (4, 11, 19):
    produk_rows[k]["harga"] = ""
# 2 baris produk duplikat (id sama persis muncul lagi)
produk_rows.append(dict(produk_rows[0]))
produk_rows.append(dict(produk_rows[7]))

# ---------- Transaksi — 320 baris ----------
# Referensi pelanggan memakai id SUMBER (POS-/ONL-), seperti dunia nyata:
# satu orang bisa bertransaksi dari dua sistem dengan dua id berbeda.
semua_id_pos = [r["id_pelanggan"] for r in pos_rows]
semua_id_onl = [r["id_pelanggan"] for r in online_rows[:50]]
semua_id_prd = [f"PRD-{n:02d}" for n in range(1, 26)]
harga_prd = {f"PRD-{n:02d}": p[2] for n, p in enumerate(PRODUK, start=1)}

trx_rows = []
for n in range(1, 321):
    id_pel = random.choice(semua_id_pos + semua_id_onl)
    id_prd = random.choice(semua_id_prd)
    t = (random.randint(1, 28), random.randint(1, 12), 2025)
    trx_rows.append({
        "id_transaksi": f"TRX-{n:04d}",
        "id_pelanggan": id_pel,
        "id_produk": id_prd,
        "tanggal": tgl_iso(t) if random.random() < 0.6 else tgl_dmy(t),  # format campur
        "jumlah": random.randint(1, 10),
        "harga_satuan": harga_prd[id_prd],
        "status": random.choice(["SELESAI", "selesai", "Selesai ", "SELESAI", "BATAL", "batal"]),
    })
# 10 harga_satuan kosong
for k in range(10):
    trx_rows[15 * k]["harga_satuan"] = ""
# 6 baris transaksi duplikat persis (id sama)
for k in range(6):
    trx_rows.append(dict(trx_rows[10 + k]))
# 8 transaksi orphan: pelanggan tidak ada di master mana pun
for k in range(8):
    yatim = dict(trx_rows[50 + k])
    yatim["id_transaksi"] = f"TRX-{321 + k:04d}"
    yatim["id_pelanggan"] = f"POS-9{k:02d}"
    trx_rows.append(yatim)
# 3 transaksi orphan produk
for k in range(3):
    yatim = dict(trx_rows[70 + k])
    yatim["id_transaksi"] = f"TRX-{329 + k:04d}"
    yatim["id_produk"] = "PRD-99"
    trx_rows.append(yatim)

# ---------- Tulis CSV ----------
def tulis(nama_file, rows, kolom):
    with open(OUT / nama_file, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=kolom)
        w.writeheader()
        w.writerows(rows)


KOL_PEL = ["id_pelanggan", "nama", "email", "no_hp", "tgl_daftar", "kota"]
tulis("pelanggan_pos.csv", pos_rows, KOL_PEL)
tulis("pelanggan_online.csv", online_rows, KOL_PEL)
tulis("produk.csv", produk_rows,
      ["id_produk", "nama_produk", "kategori", "harga"])
tulis("transaksi.csv", trx_rows,
      ["id_transaksi", "id_pelanggan", "id_produk", "tanggal", "jumlah",
       "harga_satuan", "status"])

ringkasan = {
    "pelanggan_pos_baris": len(pos_rows),
    "pelanggan_online_baris": len(online_rows),
    "orang_unik_sebenarnya": 85,
    "tumpang_tindih_pos_online": 25,
    "duplikat_di_dalam_online": dup_online,
    "email_kosong_online": 4,
    "hp_kosong_online": 2,
    "produk_baris": len(produk_rows),
    "produk_unik": 25,
    "produk_duplikat": 2,
    "produk_harga_kosong": 3,
    "transaksi_baris": len(trx_rows),
    "transaksi_duplikat_persis": 6,
    "transaksi_harga_kosong": 10,
    "transaksi_orphan_pelanggan": 8,
    "transaksi_orphan_produk": 3,
}
print(json.dumps(ringkasan, indent=2))
print(f"\nFile tertulis di: {OUT}")
