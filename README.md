# UAS SoC PicoRV32 dengan TM1638

Dokumen ini mencatat tahapan pengerjaan template yang diberikan pada laman Elok `uas-soc-design-v2` sampai bitstream akhir untuk TM1638 diprogram ke board iCESugar V1.5. Firmware dikonfigurasi menampilkan `-500355-`. Proyek mempertahankan struktur SystemVerilog interface dan sintesis Yosys dengan plugin Slang.

## Video demonstrasi

[Video Demonstrasi Program](https://drive.google.com/file/d/1x2jHyQgI1N2DNc3m7sjK7f3A2oU4YY_c/view?usp=sharing)

## 1. Kondisi awal template

Template awal berisi PicoRV32, interconnect AXI4-Lite satu master dan empat slave, ROM, RAM, serta GPIO 16-bit. Slot slave keempat belum digunakan. Belum ada driver TM1638, top level belum menyediakan sinyal display, dan pin PMOD dipetakan sebagai GPIO umum.

Selain menambahkan peripheral, alur build juga perlu dirapikan: Makefile mengacu ke direktori yang keliru untuk struktur proyek ini dan belum memiliki target simulasi. ROM template berisi image format byte per baris, sedangkan ROM membaca kata 32-bit.

### Urutan pengerjaan

1. Memeriksa top level, interface, interconnect, ROM, Makefile, dan pin constraint template.
2. Memindahkan peripheral TM1638 beserta wrapper dan mesin serial ke direktori RTL v2.
3. Menghubungkan interface bus M3 ke TM1638 dan menambahkan reset awal setelah FPGA dikonfigurasi.
4. Mengganti image ROM dengan firmware satu kata 32-bit per baris dan menetapkan jalur ROM secara eksplisit.
5. Menambahkan mapping pin TM1638 dan tiga sinyal cermin di PCF board.
6. Menyelaraskan Makefile serta membuat testbench untuk memeriksa data serial dan pola 7-segment.
7. Menjalankan simulasi, sintesis, PnR, pembuatan bitstream, lalu pemrograman FPGA.

## 2. Arsitektur akhir

PicoRV32 mengakses TM1638 lewat rangkaian berikut:

```text
PicoRV32 AXI master
        |
AXI4-Lite interconnect
        | M3 (alamat 0x0003_0000–0x0003_FFFF)
if_axi4_lite interface
        |
axi_tm1638_wrapper
        |
axi_tm1638 — driver refresh display dan scan tombol
        |
TM1638: STB, CLK, DIO
```

Interface `if_axi4_lite` tetap dipakai oleh top level dan wrapper. Daftar RTL di `tcl/soc_picorv32/build-yosys.tcl` dibaca dengan `read_slang`; modul TM1638 ditambahkan ke daftar tersebut.

### Peta alamat SoC

| Slave | Rentang alamat |
|---|---:|
| ROM | `0x0000_0000–0x0000_FFFF` |
| RAM | `0x0001_0000–0x0001_FFFF` |
| GPIO | `0x0002_0000–0x0002_FFFF` |
| TM1638 | `0x0003_0000–0x0003_FFFF` |

Register TM1638 relatif terhadap alamat dasar `0x0003_0000`:

| Offset | Register | Akses | Keterangan |
|---:|---|---|---|
| `0x00` | DISPLAY | Baca/tulis | Delapan nibble, nibble paling tinggi berada di digit paling kiri. |
| `0x04` | LEDS | Baca/tulis | Bit 0–7 mengendalikan LED1–LED8. |
| `0x08` | KEYS | Baca | Bit 0–7 berisi hasil scan tombol. |

Driver bekerja mandiri setelah reset. Urutan komunikasi TM1638 adalah mengirim `0x40` untuk mode auto-increment, `0xC0` untuk alamat display awal dan 16 byte digit/LED, `0x8F` untuk mengaktifkan display, kemudian `0x42` untuk membaca tombol. Data serial dikirim LSB lebih dahulu. Jalur DIO dilepas saat pembacaan tombol.

Untuk menyalakan LED modul dari CPU, tulis pola 8-bit ke register LEDS pada alamat `0x0003_0004`. Contohnya `0xFF` menyalakan semua LED dan `0x00` mematikannya. Firmware demo mengubah pola antara dua nilai itu secara berulang, sehingga LED1–LED8 berkedip bersama.

## 3. Firmware dan angka display

File `rtl/soc_picorv32/peripherals/firmware.hex` berisi instruksi RV32 dalam format **satu kata 32-bit per baris**. ROM dikonfigurasi dengan kedalaman 1024 kata; ukuran ini cukup untuk firmware dan menjaga pemakaian block RAM iCE40 UP5K di bawah kapasitas chip. Jalur `INIT_FILE` relatif terhadap direktori build `build/build_soc_picorv32`, tempat Yosys dijalankan.

Firmware menulis nilai packed digit `0xA500355A` ke register DISPLAY. Tiap nibble mewakili satu posisi dari kiri ke kanan:

| Digit kiri → kanan | Nilai nibble | Tampilan |
|---:|---:|---|
| 1 | `A` | `-` |
| 2 | `5` | `5` |
| 3 | `0` | `0` |
| 4 | `0` | `0` |
| 5 | `3` | `3` |
| 6 | `5` | `5` |
| 7 | `5` | `5` |
| 8 | `A` | `-` |

Driver menerjemahkan nibble `A` menjadi segmen tengah saja, yaitu tanda minus. Nol di depan otomatis dikosongkan, tetapi digit paling kanan tetap menampilkan nol jika nilainya nol. Hasil akhirnya adalah `-500355-` dengan semua delapan posisi display terpakai.

Setelah menulis nilai display, firmware menginisialisasi register LED ke nol. Di loop utama, instruksi `xori` membalik pola 32-bit dan firmware menulisnya ke offset `0x04`; peripheral memakai delapan bit terendahnya sebagai pola LED. Loop menjalankan penghitung jeda sebelum membalik pola lagi.

### Cara kerja kedipan LED

Loop firmware melakukan langkah berikut berulang kali:

1. Membalik pola LED dengan XOR `0xFFFFFFFF`. Pola bergantian antara `0x00` dan `0xFF` pada delapan bit terbawah.
2. Menulis pola tersebut ke register LEDS di `0x0003_0004`. Nilai `0xFF` menyalakan LED1–LED8; nilai `0x00` mematikannya.
3. Menjalankan penghitung jeda yang dimuat dengan `0x493E0` (300.000 iterasi), lalu kembali membalik pola.

Secara ringkas, bagian firmware itu setara dengan:

```text
pola = pola XOR 0xFF
tulis 0x0003_0004 = pola
tunggu
ulang
```

Untuk mengubah LED yang berkedip, ubah pola yang ditulis. Contohnya `0x01` hanya memilih LED1, sedangkan `0xFF` memilih semua LED. Untuk mengubah kecepatannya, ubah nilai penghitung jeda firmware: nilai lebih besar membuat kedipan lebih lambat.

## 4. Reset dan koneksi pin

Reset board aktif tinggi pada pin FPGA 18. Top level menambahkan penghitung power-on 8-bit yang menahan SoC dalam reset selama 255 siklus clock setelah konfigurasi FPGA. Clock board masuk melalui pin 35.

Pemetaan pada `cons/pcf/top_soc_picorv32_icesugarv15.pcf`:

| Sinyal | Pin FPGA | Keterangan |
|---|---:|---|
| `clock` | 35 | Clock board 12 MHz |
| `reset` | 18 | Tombol reset aktif tinggi |
| `tm_stb` | 10 | Sinyal STB/chip select TM1638 |
| `tm_clk` | 3 | Clock serial TM1638 |
| `tm_dio` | 48 | Data dua arah TM1638 |
| `tm_stb_b` | 9 | Cermin STB ke baris PMOD sebelah |
| `tm_clk_b` | 2 | Cermin CLK ke baris PMOD sebelah |
| `tm_dio_b` | 47 | Cermin DIO ke baris PMOD sebelah |

Sinyal utama dipetakan ke P1_1, P1_3, dan P1_4. Sinyal cermin dipetakan ke P1_7, P1_9, dan P1_10. GPIO lain dipetakan pada pin onboard dan PMOD yang tersisa. Hubungkan VCC modul sesuai spesifikasi modul dan pastikan GND modul tersambung bersama GND board.

Pemetaan GPIO yang tersisa di PCF:

| GPIO | Pin FPGA | GPIO | Pin FPGA |
|---:|---:|---:|---:|
| 0 | 40 | 8 | 46 |
| 1 | 6 | 9 | 44 |
| 2 | 41 | 10 | 42 |
| 3 | 39 | 11 | 37 |
| 4 | 34 | 12 | 36 |
| 5 | 31 | 13 | 38 |
| 6 | 27 | 14 | 43 |
| 7 | 25 | 15 | 45 |

## 5. Simulasi

Testbench `sim/axi_tm1638_tb.v` mengirim nilai `0xA500355A` lewat kanal tulis AXI4-Lite langsung ke peripheral, lalu memeriksa pola segmen display serta tiga frame serial dengan LED mati, menyala, lalu mati. Testbench mempercepat divider clock agar simulasi cepat. Ini menguji peripheral dan transfer pola LED, bukan simulasi penuh CPU, ROM, atau interconnect.

Jalankan:

```bat
make sim
```

Hasil yang diharapkan:

```text
PASS: display is -500355- and all module LEDs blink on/off
```

## 6. Build dan pemrograman FPGA

Toolchain OSS CAD Suite diaktifkan oleh `setenv-oss.bat`. Buka Command Prompt pada direktori proyek, lalu jalankan:

```bat
call setenv-oss.bat
make sim
make syn
make pnr
make bit
make prog
```

Setiap target build bergantung pada tahap sebelumnya: `pnr` menjalankan `syn`, `bit` menjalankan `pnr`, dan `prog` menjalankan `bit` sebelum menulis flash FPGA. Jadi untuk mengulangi seluruh build dan pemrograman, cukup jalankan `make prog` setelah mengaktifkan toolchain. Dari PowerShell, pemanggilan satu tahap dapat dilakukan seperti berikut:

```powershell
cmd /c "call setenv-oss.bat && make sim"
cmd /c "call setenv-oss.bat && make prog"
```

Target Makefile:

| Target | Fungsi |
|---|---|
| `make sim` | Kompilasi dan jalankan testbench dengan Icarus Verilog. |
| `make syn` | Sintesis RTL menggunakan Yosys dan Slang. |
| `make pnr` | Place-and-route untuk iCE40 UP5K SG48 menggunakan PCF. |
| `make bit` | Membuat file bitstream dengan `icepack`. |
| `make prog` | Build bitstream lalu program flash menggunakan `icesprog`. |
| `make clean` | Hapus hasil build proyek dan file simulasi. |
| `make cleanall` | Hapus seluruh direktori `build`. |

Hasil berada di `build/build_soc_picorv32/`. Bitstream akhir berada di `build/build_soc_picorv32/bitstream/top_soc_picorv32.bin`.

## 7. Hasil verifikasi

Pengerjaan menghasilkan:

- Simulasi peripheral lulus: display cocok dengan `-500355-` dan pola serial LED berubah dari mati ke menyala lalu mati.
- Sintesis Slang berhasil dengan pemeriksaan hierarki tanpa error.
- PnR berhasil; laporan terakhir memakai 12 dari 30 block RAM dan clock maksimum 26,32 MHz, melewati kebutuhan clock 12 MHz.
- Bitstream berukuran 104090 byte berhasil ditulis ke flash FPGA oleh `icesprog`.

Yosys masih melaporkan beberapa port PCPI/IRQ PicoRV32 yang tidak tersambung pada wrapper template. Peringatan tersebut tidak menghentikan sintesis atau PnR.

## 8. File utama

| File | Peran |
|---|---|
| `rtl/soc_picorv32/top_soc_picorv32.sv` | Integrasi CPU, bus, peripheral, reset awal, dan port TM1638. |
| `rtl/soc_picorv32/interfaces/if_axi4_lite.sv` | Interface AXI4-Lite SystemVerilog. |
| `rtl/soc_picorv32/peripherals/axi_tm1638.v` | Register AXI, pemetaan segmen, refresh display, dan scan tombol. |
| `rtl/soc_picorv32/peripherals/tm1638_serial.v` | Mesin serial TM1638. |
| `rtl/soc_picorv32/wrapper/axi_tm1638_wrapper.sv` | Penghubung interface bus dan peripheral. |
| `rtl/soc_picorv32/peripherals/firmware.hex` | Firmware demonstrasi untuk `-500355-`. |
| `tcl/soc_picorv32/build-yosys.tcl` | Daftar file RTL dan alur sintesis Slang. |
| `cons/pcf/top_soc_picorv32_icesugarv15.pcf` | Pemetaan pin board iCESugar V1.5. |
| `sim/axi_tm1638_tb.v` | Testbench komunikasi dan pola display. |
| `Makefile` | Target simulasi, sintesis, PnR, bitstream, dan program FPGA. |

