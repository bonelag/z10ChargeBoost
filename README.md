<div align="center">

# ⚡ iQOO Z10 Turbo+ Charge Boost (`v2507a_charge_boost`)

**Module tăng tốc sạc chạy hoàn toàn ở userspace (Systemless) cho iQOO Z10 Turbo+ (`V2507A` · Dimensity 9400+ / MT6991)**

[![Version](https://img.shields.io/badge/Version-v3580-orange?style=flat-square)](#)
[![Device](https://img.shields.io/badge/Device-iQOO%20Z10%20Turbo%2B%20(V2507A)-blue?style=flat-square)](#)
[![Platform](https://img.shields.io/badge/SoC-Dimensity%209400%2B%20(MT6991)-purple?style=flat-square)](#)
[![Root](https://img.shields.io/badge/Root-KernelSU%20%7C%20SukiSU%20%7C%20APatch%20%7C%20Magisk-green?style=flat-square)](#)
[![Integrity](https://img.shields.io/badge/Systemless-Zero%20%2Fsystem%20%26%20debugfs%20Mounts-brightgreen?style=flat-square)](#)

</div>

---

## ✨ Tính năng nổi bật

- **Chiếm quyền trực tiếp `DCHG_FCC`**: Ghi vào `/sys/class/vfcs_class/fchg_fcc_ma` (tương đương `force_active_votable(DCHG_FCC, "VFCS_CLASS_EVENT", ...)` trong `vfcs-core.ko`), bỏ qua các mức bóp dòng phần mềm như sáng màn hình (`INTELL_CHG_EVENT`), nhiệt độ sớm hoặc giới hạn điện trở cáp (`CABLE_R_EVENT`).
- **Mở trần công suất & Preset nhanh trên WebUI**: Hỗ trợ WebUI song ngữ **Việt / Anh** với các nút chọn nhanh **60W / 70W / 80W / 90W** (tối đa `20000 mA`), bảng phân đoạn 5 mức SOC, tinh chỉnh bảo vệ nhiệt kép (Bo mạch + Pin), tạm dừng (`pause`) và khôi phục gốc 1 chạm (`restore`).
- **Thân thiện Play Integrity (100% Systemless)**: Sử dụng `skip_mount`, đặt nhị phân tại `bin/vfcs_boost` (không mount vào `/system`), tuyệt đối không tự `mount -t debugfs` lúc chạy, giữ `umask 022`.
- **Chống đóng băng trên Android 15 (Cgroup Freezer Escape)**: Tự thoát khỏi cgroup ứng dụng của trình quản lý root về root cgroup v2 (`/sys/fs/cgroup/cgroup.procs`) và các v1 controller để watchdog/daemon không bị Android đóng băng (`do_freezer_trap`).
- **Tối ưu nền ~0% CPU khi rút sạc**: Phát hiện cắm/rút sạc không fork (`probe_fast`), tự đưa daemon về chế độ ngủ sâu khi không cắm sạc và tự trả quyền điều khiển sạch sẽ khi rút dây hoặc gỡ module.

---

## 📦 Cài đặt & Sử dụng

1. Tải tệp [`z10tbplus_charge_boost.zip`](./z10tbplus_charge_boost.zip) và flash qua **KernelSU / SukiSU Ultra / APatch / Magisk**.
2. Khởi động lại máy (lần đầu cài đặt).
3. Mở **WebUI** trực tiếp từ trình quản lý module (hoặc nhấn nút **Action** để dùng menu phím âm lượng).

### Lệnh CLI nhanh (qua `su`)

```sh
BOOST=/data/adb/modules/v2507a_charge_boost/bin/vfcs_boost

$BOOST status          # Xem trạng thái, nhiệt độ, công suất, giá trị node
$BOOST profile write 1 # 1 = Aggressive | 2 = Balanced | 3 = Stock (tắt can thiệp)
$BOOST pause           # Tạm dừng tăng tốc (trả về gốc, giữ tiến trình)
$BOOST resume          # Bật lại tăng tốc
$BOOST restore         # Trả về nguyên bản hoàn toàn (chuyển sang Stock)
$BOOST health          # Kiểm tra watchdog, daemon, heartbeat và % CPU
```

---

## ⚠️ Lưu ý vật lý & Giới hạn thực tế

- **Củ sạc & cáp sạc**: Module chỉ mở giới hạn phía **điện thoại (`DCHG_FCC`)**. Công suất đỉnh thực tế vẫn phụ thuộc vào chuẩn sạc (VFCP / UFCS / PPS / PD), dòng tối đa củ sạc cấp được và sụt áp trên dây cáp.
- **Giảm công suất khi % pin cao (~65–100%)**: Đây là **pha CV (Constant Voltage)** bắt buộc trong kernel (`vfcs_is_cv_from_platform` / `vfcs_calculate_cv_trigger_count`). Khi điện áp cell chạm ngưỡng `ffc_cv` (phụ thuộc số chu kỳ sạc / `aging_stage` và nội trở pin), nhân sẽ hạ dòng từng nấc (`100 mA ibus`) để giữ áp cell an toàn dưới `4.46–4.50V`, tránh phồng pin hoặc kích OVP phần cứng. Module **không và không nên** vượt giới hạn điện áp cell này.

---

## 🗂️ Cấu trúc dự án

| Tệp | Vai trò |
| :--- | :--- |
| `module.prop` | Metadata module (`id`, `name`, `version`, `versionCode`, mô tả). |
| `skip_mount` | Tệp rỗng báo Magisk/KSU không mount thư mục `/system` (giữ Integrity). |
| `customize.sh` | Cấp quyền thực thi `0755` cho `bin/vfcs_boost` và các script khi flash. |
| `service.sh` | Watchdog khởi động cùng hệ thống, thoát cgroup freezer và giữ daemon luôn sống. |
| `bin/vfcs_boost` | Lõi điều khiển chính: đọc cảm biến, DT table, cổng giao thức, vòng lặp ghi dòng, CLI & API cho WebUI. |
| `webroot/index.html` | Giao diện điều khiển WebUI (Việt / Anh), gọi trực tiếp `bin/vfcs_boost`. |
| `action.sh` | Menu tương tác bằng phím âm lượng khi bấm nút **Action** trong trình quản lý module. |
| `logdump.sh` | Gom log, sysfs, DT table và `dmesg` thành gói `.tar.gz` để chẩn đoán lỗi. |
| `uninstall.sh` | Trả node điều khiển về giá trị gốc và dọn sạch tệp cấu hình khi gỡ module. |

---

## 🔧 Hướng dẫn chỉnh sửa để hỗ trợ thiết bị khác (Porting Guide)

Module được viết sẵn để hỗ trợ **vivo / iQOO chạy MediaTek Dimensity** (`vfcs_class`) và có sẵn khung cho **Snapdragon** (`pmic-votable`). Để port sang một máy vivo/iQOO khác — hoặc sang hãng khác (Xiaomi, OnePlus, Realme, Pixel...) — hãy làm theo đúng các bước dưới đây.

### Bước 0: Thu thập thông số trên thiết bị đích (chạy qua ADB với quyền `su`)

```sh
# 1. Model, SoC, số cell, thông tin pin
getprop ro.product.vendor.model
getprop ro.board.platform
cat /sys/class/power_supply/battery/voltage_now /sys/class/power_supply/battery/current_now /sys/class/power_supply/battery/temp

# 2. Kiểm tra node điều khiển khả dụng
ls -la /sys/class/vfcs_class/ 2>/dev/null
ls -la /sys/class/cms_class/ 2>/dev/null
ls -la /sys/kernel/debug/pmic-votable/ 2>/dev/null
ls -la /sys/class/power_supply/battery/ /sys/class/power_supply/usb/

# 3. Đọc bảng dòng & giới hạn dòng trong Device Tree (vivo / iQOO)
find /sys/firmware/devicetree/base -maxdepth 8 -name '*fchg-curr-max*' -o -name '*normal-tc-data*' 2>/dev/null

# 4. Tìm thermal zone của bo mạch / IC sạc
for z in /sys/class/thermal/thermal_zone*; do
  printf "%s : %s = %s\n" "${z##*/}" "$(cat $z/type 2>/dev/null)" "$(cat $z/temp 2>/dev/null)"
done | grep -iE "bat|board|chg|btb|skin|shell|pmic"

# 5. Kiểm tra cgroup v2 freezer
ls -ld /sys/fs/cgroup/unfrozen /sys/fs/cgroup/cgroup.procs 2>/dev/null
```

---

### Bước 1: Đổi định danh module & đường dẫn runtime *(khuyến nghị nếu phát hành bản riêng)*

| Tệp | Cần sửa gì |
| :--- | :--- |
| `module.prop` | Đổi `id`, `name`, `version`, `versionCode`, `description`. |
| `service.sh`, `action.sh`, `logdump.sh`, `uninstall.sh`, `bin/vfcs_boost`, `webroot/index.html` | Tìm & thay thế chuỗi ID `v2507a_charge_boost` (các tệp trạng thái nằm trong `/data/adb/<id>.*` và đường dẫn `/data/adb/modules/<id>/bin/vfcs_boost`). |

---

### Bước 2: Chỉnh kênh điều khiển dòng sạc (quan trọng nhất)

| Nhóm thiết bị | Vị trí cần sửa | Chi tiết |
| :--- | :--- | :--- |
| **vivo / iQOO Dimensity** (có `/sys/class/vfcs_class/fchg_fcc_ma`) | `bin/vfcs_boost` (`NODE=...`, `votable_ready()`), `service.sh` (`CTL=...`) | Thường chạy được ngay. Kiểm tra bằng cách thử ghi 1 giá trị an toàn rồi đọc lại `fchg_fcc_ma` và kiểm tra `dmesg \| grep DCHG_FCC`. |
| **vivo / iQOO Snapdragon** (có `/sys/kernel/debug/pmic-votable`) | `bin/vfcs_boost` (`VOT_ROOT`, `VOTE_TARGETS`, `vot_resolve_targets()`, `vot_inject()`) | Kiểm tra tên votable thực tế trong `$VOT_ROOT` (thường là `DCHG_FCC`, `USER_IBAT`, `USER_IBUS`, `FCC`). Lưu ý: chỉ dùng nếu ROM/kernel đã mount sẵn `debugfs`; **không tự mount `debugfs`** nếu cần giữ Play Integrity. |
| **Hãng khác** (Xiaomi / OnePlus / Realme / AOSP...) | `bin/vfcs_boost` (`NODE`, `votable_ready()`, `write_node()`, `vot_inject()`, `restore_to_system()`) + `service.sh` (`CTL`) + `uninstall.sh` (`NODE`) | Đổi `NODE` sang node nhận giới hạn dòng của kernel đó (ví dụ `/sys/class/power_supply/battery/constant_charge_current_max` hoặc `input_current_limit`). Chú ý **đơn vị**: nhiều kernel nhận **µA** (`15000000`) thay vì **mA** (`15000`), và giá trị trả về gốc trong `restore_to_system()` / `uninstall.sh` có thể phải là giá trị gốc đã sao lưu (`ORIG_FILE`) chứ **không phải `0`** (ghi `0` ở một số driver sẽ ngắt sạc!). |

---

### Bước 3: Điều chỉnh cấu hình dòng, công suất & số cell pin (`bin/vfcs_boost`)

> [!CAUTION]
> **Phân biệt kỹ pin 1-cell và pin 2-cell nối tiếp!**
> - **Pin 1-cell (~4.45–4.50V)** như V2507A: `15600 mA ≈ 70W`, `20000 mA ≈ 90W`.
> - **Pin 2-cell nối tiếp (~8.9–9.0V)** như nhiều dòng 120W/200W: dòng pin chỉ bằng **một nửa** (`10000 mA ≈ 90W`, `13500 mA ≈ 120W`). Ghi nhầm `20000 mA` cho máy 2-cell sẽ tương đương ~180W!

Các hằng số cần cập nhật trong `bin/vfcs_boost`:

| Biến / Hàm | Vị trí gần đúng | Cách chỉnh theo máy mới |
| :--- | :--- | :--- |
| `I_LOW`, `I_MID`, `I_PEAK`, `I_MID2`, `I_LOW2` | Đầu tệp (~dòng 125) | Đặt bằng mức dòng chuẩn DT của máy mới. |
| `IBAT_DEFAULT` | ~dòng 199 | Đặt bằng giá trị DT `vivo,fchg-curr-max-ma` (hoặc dòng sạc nhanh mặc định của máy). |
| `VALID_CURRENTS` | ~dòng 247 | Danh sách các nấc mA hiển thị dưới dạng nút chọn nhanh trên WebUI (nên gồm các nấc từ bảng DT + các nấc preset W). |
| `CAL_OC`, `CAL_OC_MAX`, `CAL_MAX`, `CAL_ABS_HARD` | ~dòng 253–259 | Chỉnh trần tối đa phù hợp phần cứng máy mới (ví dụ máy 120W 2-cell nên giới hạn `CAL_OC_MAX=13500` hoặc `14000`). |
| `DT_CUR_MAX_NODE`, `DT_CUR_MAX_NODES` | ~dòng 394–399 | Thêm đường dẫn DT `vivo,fchg-curr-max-ma` thu được ở Bước 0 nếu cấu trúc DT khác `/vfcs/`. |
| `dt_candidate_dirs()`, `dt_probe()`, `_dt_set_probe()` | ~dòng 4266–4375 | Thêm thư mục chứa `normal-tc-data` của máy đích (và đồng bộ tương ứng sang `uninstall.sh`). |
| `read_cells()` | ~dòng 1466 | Đảm bảo nhận đúng `1` (1-cell) hoặc `2` (2-cell) để tính công suất và điện áp đơn cell chuẩn xác. |

---

### Bước 4: Cổng kiểm tra giao thức sạc nhanh (`protocol_ready()` trong `bin/vfcs_boost`)

Tại hàm `protocol_ready()` (~dòng 1364):
- **Ngưỡng điện áp cao (`uv`)**: Hiện trả về sẵn sàng khi `uv >= 8000000` (≥8V, phù hợp máy 1-cell sạc 9–11V) và đánh dấu `HIGHV_SEEN=1` khi `uv >= 12000000` (≥12V, cho máy 2-cell 20V). Nếu máy bạn sạc 20V (2-cell), giữ nguyên logic `HIGHV_SEEN` để không can thiệp sớm khi còn ở 5V/9V.
- **Node trạng thái giao thức**:
  - Hiện kiểm tra `/sys/class/vfcs_class/debug_main_sm` (hoặc fallback `/sys/class/cms_class/fastchg_is_ok`, `chg_protocol_support`).
  - Lưu ý trên một số máy vivo, `debug_main_sm` là node debug (`main_sm:0 INIT`) chứ không phải trạng thái thực — khi đó điều kiện `uv >= 8000000` là chốt chính.
  - Trên hãng khác, thay bằng kiểm tra `power_supply/usb/type`, `real_type` (`PD`, `USB_PD`, `PPS`, `VOOC`, `SuperVOOC`, `QC_3P0`...) hoặc `vbus >= 8V`.

---

### Bước 5: Cảm biến nhiệt độ, dòng điện và công suất (`bin/vfcs_boost`)

| Hàm | Cần kiểm tra & chỉnh sửa |
| :--- | :--- |
| `_board_zone_by_type()`, `read_temp_board()` (~dòng 670–768) | Bổ sung từ khóa `type` của `thermal_zone` bo mạch/IC sạc (từ Bước 0) và danh sách fallback `thermal_zoneXX`. |
| `read_temp_batt()` (~dòng 770) | Kiểm tra đường dẫn `/sys/class/power_supply/battery/temp` và đơn vị (thường là `0.1°C`, ví dụ `350` = `35.0°C`; `_norm_temp` tự chuẩn hóa millidegree `35000` → `350`). |
| `read_vbat()`, `read_ibat()` (~dòng 873, 1449) | Kiểm tra đơn vị `voltage_now` (µV hay mV) và `current_now` (µA hay mA, dấu `-` hay `+` khi đang sạc). |
| `read_input_power()` (~dòng 3740) | Kiểm tra node đọc điện áp/dòng đầu vào (`cms_class/chg_voltage`, `power_supply/usb/voltage_now`, `current_now`) để WebUI hiển thị đúng số Watt (W). |
| `THERM_START`, `THERM_STOP` (~dòng 269–270) | Điều chỉnh ngưỡng nhiệt bo mạch bắt đầu hạ dòng (`460` = 46.0°C) và nhả hoàn toàn (`540` = 54.0°C) cho phù hợp tản nhiệt từng máy. |

---

### Bước 6: Kiểm tra Cgroup Freezer (`service.sh` & `bin/vfcs_boost`)

- Trong `service.sh` (`cg_thaw()`, `CG_SELF_CHECK()`, `cg_move_v1()`) và `bin/vfcs_boost` (`cg_escape_pid()`):
  - Module tự ưu tiên `/sys/fs/cgroup/unfrozen/cgroup.procs`; nếu không tồn tại sẽ chuyển sang root cgroup v2 `/sys/fs/cgroup/cgroup.procs` cùng các v1 controller (`/dev/cpuctl`, `/dev/cpuset`, `/dev/memcg`, `/dev/blkio`).
  - Nếu máy đích dùng đường dẫn cgroup khác (ví dụ `/acct` hoặc `/sys/fs/cgroup/system`), bổ sung đường dẫn đó vào danh sách đích của hai hàm trên.

---

### Bước 7: Cập nhật giao diện WebUI (`webroot/index.html`)

| Phần trong `webroot/index.html` | Cần sửa gì |
| :--- | :--- |
| Thông tin máy (~dòng 1808–1810, 2149–2151) | Đổi tên máy (`iQOO Z10 Turbo+`), mã model (`V2507A`), tên SoC (`Dimensity 9400+ (MT6991)`). |
| Nút preset nhanh (~dòng 1986–1989) | Đổi `data-w` và `data-ma` cho khớp công suất & số cell của máy (ví dụ `60W/13300` → `80W/9000`, `100W/11200`, `120W/13500` cho máy 2-cell). |
| Giới hạn input & mặc định (~dòng 1818, 1879–1887, 1978, 2070, 3560, 3740) | Cập nhật giá trị `max="20000"`, `dvCap`, `capDt`, fallback `calMax` cho khớp `CAL_OC_MAX`. |
| Chuỗi mô tả song ngữ (`VI` ~dòng 2496–2617, `EN` ~dòng 2780–2901) | Cập nhật lại mô tả model, trần DT gốc và công suất tối đa trong `votNoteHtml`, `creditEdition`, `creditInfoHtml`, `safeMtkDirect`. |

---

### ✅ Checklist kiểm thử an toàn trước khi dùng cho máy mới

1. **Định dạng LF (`\n`)**: Đảm bảo toàn bộ tệp `.sh` và `bin/vfcs_boost` dùng ký tự xuống dòng **LF** (không CRLF).
2. **Kiểm tra cú pháp bằng shell Android**:
   ```sh
   for f in customize.sh service.sh action.sh logdump.sh uninstall.sh bin/vfcs_boost; do
     /system/bin/sh -n "$f" && echo "OK: $f"
   done
   ```
3. **Kiểm tra quyền & đóng gói zip**: Đảm bảo `bin/vfcs_boost` có quyền `0755` (được xử lý sẵn bởi `customize.sh`), giữ nguyên tệp `skip_mount`, và không tạo thư mục `system/` trong zip.
4. **Kiểm tra `pause` / `restore` & rút sạc**: Cắm sạc nhanh, xác nhận node được ghi đúng → chạy `vfcs_boost pause` và rút cáp để chắc chắn node trả về nguyên bản sạch sẽ, không kẹt dòng thấp.
5. **Kiểm tra không bị đóng băng**: Ẩn app quản lý root 5 phút rồi kiểm tra `cat /proc/<pid>/cgroup` (phải ở `0::/` hoặc `0::/unfrozen`) và `cat /proc/<pid>/wchan` (không phải `do_freezer_trap`).

---

## 📄 Tuyên bố miễn trừ trách nhiệm

Can thiệp dòng sạc và ngưỡng nhiệt có thể làm tăng nhiệt độ pin và tốc độ lão hóa cell nếu thiết lập quá cao. Hãy sử dụng củ sạc/cáp sạc đạt chuẩn, giữ tính năng bảo vệ nhiệt (`THERM_EN=1`) khi sử dụng hằng ngày và tự chịu trách nhiệm khi chỉnh sửa thông số cho thiết bị khác.
