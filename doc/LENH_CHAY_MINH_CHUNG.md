# Lệnh chạy lại các minh chứng trên slide (dùng khi thầy hỏi)

Chạy tất cả từ **thư mục gốc của repo** (`CE2031_Conv1D_v2/`). Công cụ: Verilator 5.020, Yosys 0.33 (đã dùng để chạy các số trên slide).
Hai target mới `make wave` và `make demo` cần các file kèm theo: `Makefile`, `tb/tb_wave.sv`, `tb/tb_de2_show.sv`, `scripts/plot_wave_slide10.py` (chép đè/chép thêm vào repo rồi commit).

## 1. Bảng ánh xạ: số trên slide → lệnh

| Số trên slide | Slide | Lệnh | Dòng kết quả mong đợi | Thời gian |
|---|---|---|---|---|
| 20.000/20.000 đầu ra khớp, v1 ≡ v2 (620.026 chu kỳ) | 3, 8, 9 | `make equiv` | `PASS equivalence: 620026 cycles, 20000 writes, 0 mismatches` | ~1 phút |
| 53 SVA, 41/41 bin, 55 lần chạy APB, 292 kiểm tra | 9 | `make regress` | `TOTAL functional bins : 41/41 (100%)`, `runs started: 55, checks: 292, errors: 0`, `PASS tb_conv1_regress` | ~2 phút |
| Netlist cổng Yosys khớp, 0 sai lệch | 9 | `make yosys` rồi `make gate` | `PASS gate-level equivalence: 620026 cycles, 20000 writes, 0 mismatches` | ~1–2 phút |
| Wrapper DE2: 704 kiểm tra, 6 lần chạy | 9, 12 | `make de2` | `PASS DE2 wrapper v2: 704 checks, 6 runs, 0 errors` | < 1 phút |
| Mutation 7/7 | 8, 9 | `make mutation` (= `scripts/mutation_check.sh`) | `mutation score: 7 / 7 detected`; kết quả đã lưu ở `reports/mutation_report.txt` | ~10 phút (chỉ chạy nếu thầy yêu cầu) |
| Dạng sóng slide 10 | 10 | `make wave` rồi `python3 scripts/plot_wave_slide10.py reports/conv1_v2_wave.vcd reports/wave_slide10.png` | tạo `reports/conv1_v2_wave.vcd` và `reports/wave_slide10.png` | < 1 phút |
| Giá trị HEX/LED slide 12 | 12 | `make demo` | 3 dòng `POINT ... LEDG=10 ...`: HEX1:HEX0 = 63, 6E, 03 | < 1 phút |
| Chạy tất cả (trừ mutation) | | `make equiv && make de2 && make regress && make yosys && make gate` | các dòng PASS ở trên | ~5 phút |

Ghi chú: các số "56 ca requant có hướng" và "20.000 đầu ra trên cửa sổ 0, 6, 20, 80" là của testbench phiên bản đầu (v1), không có trong các target ở trên.

## 2. Chạy lại dạng sóng và chèn vào slide 10

```bash
make wave                                   # tạo reports/conv1_v2_wave.vcd (4200 chu kỳ, APB START cửa sổ 0)
python3 scripts/plot_wave_slide10.py reports/conv1_v2_wave.vcd reports/wave_slide10.png
```

Cần `matplotlib` (`pip install matplotlib`). Ảnh tạo ra có tỉ lệ 2997×923, giống ảnh đang ở slide 10.

**Chèn vào slide:** mở slide 10, nháy phải vào ảnh dạng sóng → *Change Picture* (Đổi hình ảnh) → chọn `wave_slide10.png`. Khung ảnh nằm ở khoảng x = 1,27", y = 2,03", rộng 10,8", cao 3,33" (khung viền màu đen quanh ảnh giữ nguyên). Chú thích dưới ảnh đã ghi rõ là mô phỏng v2.

**Xem bằng GTKWave** (nếu thầy muốn xem sóng thật thay vì ảnh vẽ):

```bash
gtkwave reports/conv1_v2_wave.vcd
```

Thêm tín hiệu (SST → `tb_wave.dut`):
`clk`, `u_engine.state`, `u_engine.t_cnt`, `u_engine.k_cnt`, `u_engine.x_pe`, `u_engine.w_pe`, `u_engine.acc_pe`,
`u_engine.u_requant.valid_i`, `u_engine.u_requant.valid_o`, `u_engine.u_requant.result_o`, `u_engine.out_we`, `u_engine.out_data`.
Đặt Data Format = *Signed Decimal* cho x_pe, w_pe, acc_pe, out_data. Cuộn tới khoảng **63.400–64.100 ns** để thấy đầu ra t = 102 (slot 0, kênh 0): acc −533 → −478 → 284 → 592 → 1122 → 800 → 987 → **588**, `result_o` = 3, `out_data` = 3 (0x03). `out_we` lên ở ~64.030 ns.

Tên trạng thái trên ảnh: `set/wait/do` = các bước MAC (S_MAC_*), `rset/rmem/rdo/rwait` = các bước requant (S_REQ_*), `WR` = S_WRITE, `NXT` = S_NEXT.

## 3. Ảnh DE2 (slide 12, A7, A8)

- **Slide 12**: 3 ảnh chụp bo DE2: cửa sổ 1/kênh 2/vị trí 000 → 02; cửa sổ 2/kênh 2/vị trí 0x138 → 03; cửa sổ 3/kênh 2/vị trí 0x271 (=625, ngoài dải) → ô trống. Giá trị mong đợi: `python3 scripts/expected_lookup.py get 1 2 0` (tương tự `get 2 2 312`, `get 3 2 625`).
- **A8**: mô phỏng (không phải ảnh bo) cho 3 điểm khác. `make demo` dùng `tb/tb_de2_show.sv`, giữ KEY1, chạy wrapper `de2_conv1_demo` qua các điểm demo và in mã 7 đoạn HEX7..0 cùng LEDG. Kết quả: LEDG = `10`, HEX1:HEX0 = 63, 6E, 03.
- **A7**: ảnh tổng thể bo khi demo.

## 4. Đường tới hạn (phụ lục A1–A4)

Số liệu lấy từ báo cáo TimeQuest của bản cuối (Quartus: *Tools → TimeQuest Timing Analyzer → Report Timing → Setup, CLOCK_50*):
- đường 1: `u_requant|shift_reg[0]` → `u_requant|result_o[3]`, trễ dữ liệu 19,029 ns, 88 mức logic, slack +1,033 ns, Fmax 52,72 MHz;
- trễ: cell 10,171 ns (53%), kết nối 8,608 ns (45%), uTco 0,250 ns (1%).

Các khối trung gian A–E trong hình phóng to được suy ra từ `rtl/core/requant_unit.sv` (báo cáo chỉ cho điểm đầu/cuối). Muốn có danh sách cell chính xác: mở tab **Data Path** của đường 1 trong TimeQuest.

## 5. Khi thầy hỏi về bo mạch

- Nếu thầy hỏi chính xác bitstream nào được nạp lên bo, hãy trả lời đúng sự thật. Thiết kế cuối có cùng chân, cùng cách hiển thị, cùng giá trị mong đợi và tương đương chu kỳ-từng-chu-kỳ với thiết kế đã demo (620.026 chu kỳ, 0 sai lệch, RTL và mức cổng, `make equiv`, `make gate`), cộng 704 kiểm tra wrapper DE2 (`make de2`).
- Dạng sóng slide 10 là mô phỏng, vì tín hiệu bên trong engine không đo được trên bo.
- Công suất 169,42 mW là ước lượng vectorless của PowerPlay, không phải đo thực tế (báo cáo công suất có ngày 7/12, trước lần biên dịch cuối).
