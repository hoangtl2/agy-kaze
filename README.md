# agy-kaze

Bộ điều phối siêu gọn cho **Antigravity Desktop trên Fedora Linux** (chỉ giữ tinh gọn lớp wrapper, không chép code hay video upstream vào Git):

- **Lớp 1 — [furinamikuvn/antigravity-custom-theme-mod](https://github.com/furinamikuvn/antigravity-custom-theme-mod):**
  Ảnh nền tĩnh trên Fedora, hiệu ứng kính mờ pre-bake, **khung nhập liệu kính mờ**, Boot HUD (màn hình khởi động + voice), Sketch Reveal, Custom Greeting và nút `Custom theme` (chạy daemon Rust qua `systemd --user`).
- **Lớp 2 — [eosglyph/agy-claude-studio](https://github.com/eosglyph/agy-claude-studio) (Minimal Overlay):**
  Chỉ bật mặc định 3 điểm nhấn trên khung chat: **con cua pixel Clawd** (`mascot: "crab"`), **thanh kéo suy luận ChatGPT Starry Nebula** (`Low / Medium / High / XHigh`), và **con trỏ gõ mượt** (`smoothCaret: true`). Tắt toàn bộ nền đặc, dock phải, thống kê và auto-relaunch để hòa hợp với lớp 1.
- **Lớp 3 — `agy-kaze`:**
  Cài đặt an toàn theo commit/SHA-256 đã pin, cập nhật chủ động không mất `theme_config.json` / `user_media/`, quay lui tức thì (`rollback.sh`), và gắn cờ `--remote-debugging-port=0` vào launcher desktop.

---

## Yêu cầu hệ thống (Fedora Linux)

- `git`, `cargo` / `rustc`, `node >= 22`, `curl`, `sha256sum`, `jq`, `python3`, `flock`, `systemctl --user`.
- Toàn bộ dữ liệu runtime được tách ra `~/.local/share/agy-kaze/`, nên di chuyển thư mục repo `agy-kaze` không làm hỏng dịch vụ nền.

---

## Cách sử dụng

1. **Kiểm tra trước khi cài (không sửa hệ thống):**
   ```bash
   ./setup.sh --dry-run
   ```
2. **Cài đặt hoàn chỉnh (đóng hẳn Antigravity trước khi chạy):**
   ```bash
   ./setup.sh
   ```
   Sau khi cài xong, **mở Antigravity từ menu ứng dụng**.
3. **Kiểm tra sức khỏe 4 tầng:**
   ```bash
   ./status.sh
   ```
4. **Cập nhật khi Antigravity hoặc 2 repo gốc có bản mới:**
   - Sau khi lấy bản mới của agy-kaze, chạy lệnh dưới đây. Thay đổi CSS, ảnh, preset hoặc script patch sẽ tạo bản build Furina mới, kể cả khi pin upstream giữ nguyên.
     ```bash
     ./update.sh
     ```
   - Kéo bản mới nhất từ upstream (hiển thị diff & SHA-256 trước khi duyệt):
     ```bash
     ./update.sh --latest
     ```
     *(Thêm `--save-pin` nếu muốn lưu mốc mới vào `config/upstream.env`.)*
5. **Quay lui về bản trước (chạy được hoàn toàn offline):**
   ```bash
   ./rollback.sh
   ```
6. **Gỡ cài đặt:**
   ```bash
   ./uninstall.sh          # Giữ lại ảnh/video & config cá nhân
   ./uninstall.sh --purge  # Xóa sạch cả dữ liệu cá nhân (có hỏi xác nhận)
   ```
7. **Chạy bộ kiểm thử tự động cô lập:**
   ```bash
   ./tests/run-tests.sh
   ```

---

## Lưu ý thực tế trên Fedora

- **Menu ứng dụng vs Terminal CLI:** `agy-kaze` chỉ gắn `--remote-debugging-port=0` vào `~/.local/share/applications/antigravity.desktop` và giữ nguyên `~/.local/bin/antigravity`. Nếu mở từ terminal, hãy chạy `antigravity --remote-debugging-port=0`.
- **Chế độ nền an toàn trên Fedora Wayland (`niri` / hybrid GPU):** Khi build Furina, `agy-kaze` tự động loại bỏ toàn bộ video MP4 và vô hiệu hóa chế độ video (`scripts/patch-furina-no-video.py`), chỉ giữ nền **Ảnh tĩnh** để tránh lỗi giải mã phần cứng H.264 gây đen màn hình khi chuyển preset. Mặc định khi cài mới đặt `wpMode: "image"`, `sketchReveal: false`, `bootIntro: false` trong `~/.local/share/agy-kaze/data/theme_config.json`.
- **Bộ gõ tiếng Việt (IBus / Fcitx5):** Nếu thấy `smoothCaret: true` làm mất gạch chân preedit hoặc lệch dấu khi gõ tiếng Việt, hãy đổi `"smoothCaret": false` trong `~/.gemini/antigravity/plugin_data/agy-claude-studio/config.json` (lần `./update.sh` sau sẽ vẫn giữ nguyên tùy chỉnh này của bạn).
- **Checklist kiểm tra giao diện sau khi mở app:**
  - Nền ảnh tĩnh + khung nhập liệu kính mờ của Furina hiển thị đầy đủ, không bị đen màn hình.
  - Ở màn hình chào, kiểm tra ảnh nền, vương miện và Clawd. Thu hẹp cửa sổ rồi gõ tiếng Việt để kiểm tra dấu đang soạn và vị trí hai vật trang trí.
  - Mở hội thoại có code và bảng. Các tin nhắn cũ có viền tĩnh. Khi đưa focus vào ô nhập, một vệt sáng ngắn xuất hiện nếu hệ thống cho phép chuyển động.
  - Thanh kéo Effort chuyển mượt qua 4 mức `Low / Medium / High / XHigh`.

---

## Giấy phép & Ghi nhận

Phát hành theo giấy phép **MIT** (xem [LICENSE](LICENSE)), xây dựng trên hai dự án mã nguồn mở MIT:
- [furinamikuvn/antigravity-custom-theme-mod](https://github.com/furinamikuvn/antigravity-custom-theme-mod)
- [eosglyph/agy-claude-studio](https://github.com/eosglyph/agy-claude-studio)
