<div align="center">

# agy-kaze

**Giao diện chat tùy biến cho Antigravity Desktop trên Linux**

Ảnh nền tĩnh với hiệu ứng ánh sáng và chuyển động ở hai bên, hai bộ preset thiết kế riêng (**1-Liz** & **Itachi**), kết hợp các điểm nhấn chọn lọc từ Claude Studio.

[![Linux](https://img.shields.io/badge/Linux-systemd--user-242d40?style=for-the-badge&logo=linux&logoColor=f0d28a)](#cài-lần-đầu)
[![Rust](https://img.shields.io/badge/Rust-daemon-242d40?style=for-the-badge&logo=rust&logoColor=ffab86)](#phát-triển-và-ghi-nhận)
[![Node.js 22+](https://img.shields.io/badge/Node.js-22%2B-242d40?style=for-the-badge&logo=nodedotjs&logoColor=8eda84)](#2-kiểm-tra-công-cụ)
[![Python](https://img.shields.io/badge/Python-3-242d40?style=for-the-badge&logo=python&logoColor=ffd066)](#cài-lần-đầu)
[![Bash](https://img.shields.io/badge/Bash-scripts-242d40?style=for-the-badge&logo=gnubash&logoColor=8cdfb0)](#cập-nhật)
[![CSS](https://img.shields.io/badge/CSS-no%20live%20blur-242d40?style=for-the-badge&logo=css&logoColor=c0a6ff)](#preset-đi-kèm)
[![MIT License](https://img.shields.io/badge/License-MIT-242d40?style=for-the-badge)](LICENSE)

[Preset](#preset-đi-kèm) · [Cập nhật](#cập-nhật) · [Cài lần đầu](#cài-lần-đầu) · [Khắc phục sự cố](#khắc-phục-sự-cố) · [Gỡ cài đặt](#dữ-liệu-và-gỡ-cài-đặt)

<br>

![Hai preset 1-Liz và Itachi với ảnh nền và biểu tượng của từng bộ](docs/presets.webp)

</div>

## Preset đi kèm

| Preset | Concept | Điểm nhấn giao diện |
| --- | --- | --- |
| **1-Liz** *(mặc định)* | *Velvet Encore · Ruby & Champagne* | Ảnh nền sân khấu bokeh tím, khung nhập liệu viền ánh champagne–tím có **vương miện ruby** và **sóng âm sáng theo nhịp gõ**, thêm **mèo hoàng gia sân khấu** đậu cạnh cua Clawd; thẻ trả lời gắn **micro sân khấu** và họa tiết **lụa satin**. |
| **Itachi** | *Tsukuyomi · Trăng máu và đàn quạ* | Ảnh nền trăng máu trên núi, khung nhập liệu có **đàn quạ**, lông vũ và **Mangekyou Sharingan tự xoay theo nhịp gõ**, thêm **quạ mắt Sharingan** đậu cạnh cua Clawd; thẻ trả lời gắn huy hiệu **Susanoo** và **gia huy quạt Uchiha** ở khung trích dẫn. |

Mở **Custom theme** ngay trong Antigravity để chuyển nhanh giữa `1-Liz`, `Itachi` hoặc ảnh nền cá nhân của bạn.

### Hiệu ứng nền

**1-Liz** có hai vòng đèn cong phía trên sân khấu, ánh champagne và hồng trên khán đài cùng những hàng lightstick ở mép dưới.

**Itachi** mở ra mặt hồ dưới trăng máu. Qua cành phong là những dải mây mỏng, ngôi chùa bên trái và cổng torii bên phải. Ánh đèn dọc bờ hồ phản chiếu trên nước. Lời chào đầu cuộc trò chuyện cũng có hình cổng torii.

Để xem trọn cảnh, chọn **Itachi** cho cả giao diện lẫn bong bóng và bật **Điện ảnh**. Vòng sáng quanh trăng xoay khi AI suy nghĩ. Lúc gửi tin hay nhận phản hồi, mặt nước sáng lên trong chốc lát. Nhấp đúp vào quạ để hai đàn bay lệch nhịp từ hai bờ, hoặc nhấn giữ để kéo dài hiệu ứng. Trên cửa sổ rộng tối đa 680 px chỉ còn đàn quạ bên phải. Khi khung nhập, mã hay bảng nhận tiêu điểm, mặt nước ngừng chuyển động.

Trong **Custom Theme → Hiệu ứng nền**, chọn một trong bốn mức. Ứng dụng ghi nhớ lựa chọn trên máy cho cả hai preset. Nút **Reset** của Custom Theme đưa mức này về **Điện ảnh** cùng các thiết lập khác.

| Chế độ | Khi không thao tác | Khi tương tác |
| --- | --- | --- |
| Điện ảnh | Đầy đủ cảnh và chuyển động | Hiệu ứng ở mép phải |
| Dịu nhẹ | Ánh sáng mờ, chuyển động chậm, ẩn sóng sáng và quầng trăng | Giảm độ sáng |
| Chỉ phản hồi | Ảnh gốc | Hiệu ứng ở mép phải |
| Tắt | Ảnh gốc | Không có hiệu ứng nền |

Với khung nhập đồng bộ của hai preset, nền phản hồi khi gửi tin và khi linh vật chuyển từ `thinking` sang `happy`. Nhấp đúp vào mèo hoặc quạ để tung kim tuyến (Liz) hay gọi đàn quạ (Itachi). Nhấn giữ **450 ms** để xem phiên bản kéo dài. Giao diện chính quyết định hiệu ứng nền, kể cả khi dùng kiểu bong bóng khác. Khung nhập tối giản chỉ giữ phần cảnh nền.

Ở mức **Điện ảnh**, hai luồng sáng hoặc hai lớp lông quạ dịch vào trong khi linh vật ở trạng thái suy nghĩ. Nền giữ trạng thái này đến khi khung cuối cùng kết thúc suy nghĩ. Khi gửi và nhận câu trả lời, ánh sáng ở mép trái chuyển động theo hai hướng ngược nhau, phối hợp với hiệu ứng bên phải.

Khi khung soạn thảo, khối mã hoặc vùng cuộn bảng nhận tiêu điểm, chuyển động thường trực tạm dừng và dịu xuống. Ảnh cá nhân giữ nguyên. Các hiệu ứng CSS dừng khi cửa sổ bị ẩn và không hiển thị khi bật giảm chuyển động, tương phản cao hoặc chế độ trình duyệt chia đôi có vùng trong suốt.

Để thử trước khi cài, mở [bản xem trước](docs/preview.html), bật **Xem nền** rồi chọn **Giao diện** và **Bong bóng**. Bấm **Ảnh gốc** để ẩn các lớp trang trí và bấm lần nữa để so sánh. Thử **Đang suy nghĩ → Trả lời xong**, rồi **Nhấp đúp** hoặc **Nhấn giữ**. Chọn **Đặt lại cảnh** để trở về trạng thái nghỉ. Tắt **Xem nền** để kiểm tra độ dễ đọc của mã và bảng trong hội thoại mẫu. Lựa chọn trên trang xem trước nằm trong URL và không ảnh hưởng thiết lập Antigravity.

### Vì sao dùng agy-kaze?

- **Nhẹ và ổn định trên Linux / Wayland:** chỉ dùng ảnh nền tĩnh (loại bỏ video MP4 gây đen màn hình), không dùng `backdrop-filter: blur()` thời gian thực hay `:has()`, tự tạm dừng animation nhàn rỗi khi ẩn cửa sổ, tối ưu nén gọn CSS/SVG trước khi nạp và daemon Rust chạy gọn qua `systemd --user`.
- **Phối hợp sạch hai lớp:** bộ máy theme [Furina](https://github.com/furinamikuvn/antigravity-custom-theme-mod) đi cùng 3 điểm nhấn chọn lọc của [Claude Studio](https://github.com/eosglyph/agy-claude-studio) (cua Clawd, thanh chọn mức suy luận, con trỏ mượt) được khóa 10 guardrail chống xung đột, tương thích bộ gõ tiếng Việt IME và hỗ trợ khung chat hẹp (320px–540px) lẫn chế độ tương phản cao (`prefers-contrast: more`).
- **Cập nhật an toàn, quay lui offline:** pin phiên bản theo commit & SHA-256 trong [config/upstream.env](config/upstream.env), giữ nguyên preset và ảnh cá nhân, hỗ trợ `./rollback.sh` (và `--dry-run`) khi không có mạng, cùng kiểm tra sức khỏe 4 tầng bằng `./status.sh` (hỗ trợ `--json` và gợi ý lệnh khắc phục).

---

## Cập nhật

> [!IMPORTANT]
> Đóng hẳn Antigravity trước khi chạy `./update.sh` hoặc `./rollback.sh`, và chạy lệnh bằng đúng tài khoản đang dùng Antigravity.

Mở terminal trong thư mục repo và chạy:

```bash
git pull --ff-only && ./update.sh
```

Mở lại Antigravity **từ menu ứng dụng**, rồi chạy `./status.sh` để kiểm tra 4 tầng kết nối. Bản cập nhật luôn giữ nguyên preset đang chọn và ảnh cá nhân.

> [!TIP]
> Nếu bạn đang tự sửa CSS hoặc preset trên máy, chỉ cần chạy riêng `./update.sh` để áp dụng các file cục bộ. Nếu Git báo xung đột khi kéo bản mới, hãy lưu thay đổi của bạn trước khi thử lại.

<details>
<summary><strong>Xem trước, cập nhật upstream hoặc quay lui</strong></summary>

| Mục đích | Lệnh trong thư mục repo |
| --- | --- |
| So sánh bản đang cài, kiểm tra drift & guardrail (chỉ đọc) | `./update.sh --dry-run` |
| Xem và duyệt phiên bản mới từ Furina và Claude Studio | `./update.sh --latest` |
| Lưu các phiên bản vừa duyệt cho lần cập nhật sau | `./update.sh --latest --save-pin` |
| Kiểm tra kế hoạch & checksum trước khi quay lui (chỉ đọc) | `./rollback.sh --dry-run` |
| Quay về bản trước khi còn bản dự phòng, kể cả khi offline | `./rollback.sh` |
| Kiểm tra công cụ, Wayland/IME, preset và trạng thái (chỉ đọc) | `./scripts/doctor.sh` (hoặc `--json`) |
| Kiểm tra sức khỏe 4 tầng dạng JSON (tự động hóa / CI) | `./status.sh --json` |

Mặc định, script dùng phiên bản đã pin trong [config/upstream.env](config/upstream.env). Với `--latest`, hãy kiểm tra kỹ commit và mã SHA-256 trước khi xác nhận; thêm `--save-pin` để ghi mốc mới vào repo.

</details>

---

## Cài lần đầu

### 1. Chuẩn bị môi trường Linux

Cài sẵn **Antigravity Desktop** và mở terminal trong phiên desktop có `systemd --user`. Fedora Workstation là môi trường đã kiểm thử đầy đủ; các bản phân phối Linux khác dùng `systemd --user` đều chạy chung script khi cài đủ các công cụ bên dưới.

Chọn nhóm phù hợp (chỉ dùng `sudo` cho trình quản lý gói):

<details>
<summary><strong>Ubuntu · Debian · Linux Mint · Pop!_OS</strong> — APT</summary>

```bash
sudo apt update
sudo apt install build-essential git curl ca-certificates jq python3 util-linux coreutils
```

Nếu chưa có Rust hoặc Node.js 22+, cài thêm theo bước 2. Một số bản Ubuntu LTS và Debian mặc định dùng Node.js cũ hơn 22.

</details>

<details>
<summary><strong>Fedora Workstation</strong> — DNF</summary>

```bash
sudo dnf install gcc git curl ca-certificates jq python3 util-linux coreutils rust cargo nodejs
```

Nếu bạn tự quản lý Rust hoặc Node.js (qua `rustup`, `nvm`, ...), có thể bỏ hai gói tương ứng khỏi lệnh trên.

</details>

<details>
<summary><strong>Arch Linux · EndeavourOS · Manjaro</strong> — pacman</summary>

Lệnh sau đồng thời cập nhật gói hệ thống. Nếu đã dùng `rustup`, bỏ `rust` khỏi danh sách.

```bash
sudo pacman -Syu --needed base-devel git curl ca-certificates jq python util-linux coreutils rust nodejs
```

</details>

<details>
<summary><strong>Linux khác có systemd</strong></summary>

Cài các gói tương đương bằng trình quản lý gói của hệ điều hành: Bash, Git, `curl`, `jq`, Python 3, GNU `coreutils`, `util-linux`, trình liên kết C, Rust/Cargo và Node.js 22+. Antigravity phải chạy trong cùng phiên người dùng với dịch vụ theme.

</details>

### 2. Kiểm tra công cụ

Chạy lệnh chẩn đoán chỉ đọc để kiểm tra nhanh toàn bộ công cụ, `systemd --user`, phiên Wayland/IME và tính toàn vẹn preset:

```bash
./scripts/doctor.sh
```

Hoặc kiểm tra thủ công từng thành phần:

```bash
node --version
rustc --version
cargo --version
systemctl --user is-system-running
```

- **Node.js từ 22 trở lên:** nếu thiếu hoặc quá cũ, cài bản LTS cho Linux theo [hướng dẫn Node.js](https://nodejs.org/en/download).
- **Rust stable và Cargo:** nếu thiếu, cài theo [hướng dẫn rustup](https://rustup.rs/) hoặc chạy `rustup update stable`, rồi mở lại terminal để kiểm tra.
- **`systemd --user`:** script chấp nhận trạng thái `running` hoặc `degraded` miễn kết nối được với phiên người dùng.

### 3. Cài đặt và kích hoạt

```bash
git clone https://github.com/hoangtl2/agy-kaze.git
cd agy-kaze
./setup.sh --dry-run
```

Bước `--dry-run` hiển thị đường dẫn và phiên bản sẽ cài mà không sửa hệ thống. Khi đã sẵn sàng, **đóng hẳn Antigravity** rồi chạy:

```bash
./setup.sh
```

Mở lại Antigravity **từ menu ứng dụng**, chọn **Custom theme → 1-Liz hoặc Itachi** (mặc định khi cài mới là **1-Liz**), rồi chạy `./status.sh` để xác nhận kết nối.

---

## Khắc phục sự cố

| Hiện tượng | Cách xử lý |
| --- | --- |
| Thiếu công cụ khi cập nhật | Xem lại [Cài lần đầu](#cài-lần-đầu), bổ sung gói theo bản Linux đang dùng rồi chạy lại `./update.sh`. |
| Theme chưa hiện hoặc báo `stale_port_file` | Thoát hẳn Antigravity, mở lại từ menu ứng dụng rồi chạy `./status.sh`. Nếu thiếu launcher người dùng, mở bằng `antigravity --remote-debugging-port=0`. |
| CDP báo `alive` nhưng Furina báo `No Antigravity CDP page targets found` | Nếu đang dùng bản cũ, đóng hẳn Antigravity, chạy `./update.sh`, mở lại từ menu rồi kiểm tra `./status.sh`. Với giao diện HTTP, Furina cần đọc được `/proc` để xác minh hai cổng thuộc Antigravity và tiến trình con `language_server`. |
| Không kết nối được `systemd --user` | Mở terminal ngay trong phiên desktop của tài khoản chạy Antigravity. Kiểm tra bằng `systemctl --user status antigravity-custom-theme.service`. |
| Sửa CSS mà Furina lại clone và build | Mã bản build gồm commit Furina và mã kiểm tra của preset, ảnh, CSS và script patch. Script tự dùng lại bản đã build khi mã khớp và đủ file. |
| Gõ tiếng Việt bị lệch dấu với IBus/Fcitx5 | Đặt `"smoothCaret": false` trong file cấu hình Claude Studio bên dưới rồi mở lại ứng dụng (`./update.sh` sẽ giữ nguyên tùy chỉnh này). |
| Cập nhật bị gián đoạn và yêu cầu phục hồi | Đóng hẳn Antigravity rồi chạy `./rollback.sh` trong thư mục repo. |

---

## Dữ liệu và gỡ cài đặt

| Dữ liệu | Đường dẫn mặc định |
| --- | --- |
| Preset đang dùng | `~/.local/share/agy-kaze/data/theme_config.json` |
| Ảnh cá nhân | `~/.local/share/agy-kaze/data/user_media/` |
| Tùy chọn Claude Studio | `~/.gemini/antigravity/plugin_data/agy-claude-studio/config.json` |
| Launcher được thêm cờ kết nối | `~/.local/share/applications/antigravity.desktop` |

Đóng hẳn Antigravity trước khi gỡ cài đặt:

```bash
./uninstall.sh --dry-run  # Xem trước kế hoạch gỡ cài đặt (chỉ đọc)
./uninstall.sh            # Gỡ cài đặt và giữ lại dữ liệu cá nhân
./uninstall.sh --purge    # Xóa sạch cả dữ liệu cá nhân (có hỏi xác nhận)
```

---

## Phát triển và ghi nhận

- Preset được khai báo trong [config/custom-themes.json](config/custom-themes.json), mã pin upstream trong [config/upstream.env](config/upstream.env), ảnh và CSS trong [assets/](assets/).
- Mở [docs/preview.html](docs/preview.html) (hoạt động 100% offline hoặc qua `python3 -m http.server --bind 127.0.0.1`) để xem trước và thử nhanh các cử chỉ/pose, giả lập `prefers-reduced-motion` và theo dõi DOM/rig trực tiếp cho `1-Liz` và `Itachi`.
- Chạy `./scripts/inspect-presets.py --strict` để kiểm tra ngân sách dung lượng CSS/SVG, guardrail và phát hiện asset dư thừa/trùng lặp.
- Chạy `./scripts/bench-runtime.mjs --strict` để đo hiệu năng VM, số DOM node/timer và xác minh zero-leak cho hai rig và bộ phản hồi khung soạn thảo.
- Chạy `./tests/run-tests.sh` để chạy bộ kiểm thử tự động trong môi trường cô lập.
- Chạy `node tests/atmosphere.mjs` với Playwright và Chromium để kiểm tra chuyển động nền, phản hồi, đổi preset và chế độ hỗ trợ tiếp cận. Thêm đường dẫn thư mục đầu ra sau tên script để chụp ảnh trước và sau khi nhấp đúp.

### Kết quả kiểm tra lần 6 (trước khi thêm hiệu ứng nền)

196/196 kiểm thử đạt. Cả 10 thiết lập bảo vệ giữ nguyên so với `origin/main`. CSS nhúng chiếm 205.566 byte. Không có tệp thừa hoặc trùng lặp trong 26 tệp tài nguyên (478,45 KiB).

| Preset | CSS nhúng | Đỉnh DOM / bộ hẹn giờ trong 1 khung | Xử lý 3.000 chu kỳ trên Node, từ `main` đến bản mới |
| --- | ---: | ---: | ---: |
| 1-Liz | 46,82 KiB | 26 / 3 | 83,84 → 61,57 ms |
| Itachi | 153,93 KiB | 72 / 7 | 122,28 → 87,31 ms |

Thời gian trên là trung vị 12 lượt mô phỏng gửi tin, đổi tư thế và thao tác chuột. Trong Firefox headless, 1-Liz đạt khoảng 60 FPS và Itachi đạt 50,7 FPS, gần bằng `main`. Chưa đo RAM hay FPS trong Antigravity.

Chạy `node --expose-gc ./scripts/bench-runtime.mjs --strict --iterations=10000` để xem phân vị thời gian từng thao tác và bộ nhớ Node sau thu gom rác. Cả hai preset vượt qua 10.000 chu kỳ với hai khung độc lập, hủy nhấn giữ khi mất tiêu điểm, xử lý đúng Enter khi gõ IME và dọn sạch tài nguyên khi tháo hiệu ứng.

### Ghi nhận

- [Furina](https://github.com/furinamikuvn/antigravity-custom-theme-mod) cung cấp bộ máy theme nền; `agy-kaze` dùng ảnh tĩnh và chạy dịch vụ qua `systemd --user`.
- [Claude Studio](https://github.com/eosglyph/agy-claude-studio) bổ sung cua Clawd, thanh chọn mức suy luận và con trỏ gõ mượt.

Mã nguồn `agy-kaze` được phát hành theo [giấy phép MIT](LICENSE).
