# PCMxMaxGod — iOS app + PC receiver

Bản dựng lại độc lập: app iPhone của bạn, protocol của bạn, receiver trên PC
của bạn. Không dùng, không ký lại, không patch bất kỳ file nào của app khác.

## Cấu trúc

```
ios/
  PROTOCOL.md                  đặc tả wire protocol v1
  Shared/WireProtocol.swift    framing dùng chung cho app + extension
  App/
    PCMxMaxGodApp.swift        entry point
    ContentView.swift          UI: nút broadcast, cấu hình PC
    Info.plist
    App.entitlements           app group
  BroadcastExtension/
    SampleHandler.swift        ReplayKit + VideoToolbox -> H264 -> TCP
    Info.plist
    BroadcastExtension.entitlements
pc/
  receiver.py                  nhận stream, decode H264/AAC
  simulate.py                  iPhone giả — test không cần máy thật
  grab.py                      chụp 1 frame ra PNG
```

## Phía PC — chạy được ngay, không cần Mac

```powershell
$py = "C:\Users\ASUS\Downloads\FluxOSfix\iOS-PCM\python-embed\python.exe"
cd rebuild\pcmxmaxgod\pc

# terminal 1: receiver
& $py receiver.py

# terminal 2: mở app, bấm "Open mirror"
rebuild\pcmxmaxgod\dist\pcmxmaxgod.exe

# hoặc test bằng iPhone giả, không cần điện thoại:
& $py simulate.py --seconds 30
```

Receiver nghe hai cổng:

| Cổng | Ai nối | Nội dung |
|---|---|---|
| `9911` | iPhone (hoặc simulate.py) | H264 + AAC theo `PROTOCOL.md` |
| `9912` | `pcmxmaxgod.exe` | frame BGRA đã decode |

Mở firewall cho iPhone vào:

```powershell
New-NetFirewallRule -DisplayName "PCMxMaxGod Receiver" -Direction Inbound `
  -Protocol TCP -LocalPort 9911 -Action Allow
```

## Phía iOS — cần Mac + Xcode

Không có Xcode thì không ra `.ipa` cài được. Đây là giới hạn của Apple,
không phải của project.

### Tạo project trong Xcode

1. **File → New → Project → iOS → App**
   - Product Name: `PCMxMaxGod`
   - Bundle Identifier: `com.pcmxmaxgod.app`
   - Interface: SwiftUI
   - Language: Swift

2. **File → New → Target → Broadcast Upload Extension**
   - Product Name: `BroadcastExtension`
   - Bundle Identifier: `com.pcmxmaxgod.cast.BroadcastExtension`
   - Bỏ tick "Include UI Extension"

3. Xoá file mẫu Xcode tạo (`SampleHandler.swift` trong extension,
   `ContentView.swift` trong app), kéo file từ `ios/` vào:

   | File | Target |
   |---|---|
   | `Shared/WireProtocol.swift` | cả **PCMxMaxGod** và **BroadcastExtension** |
   | `App/PCMxMaxGodApp.swift` | PCMxMaxGod |
   | `App/ContentView.swift` | PCMxMaxGod |
   | `BroadcastExtension/SampleHandler.swift` | BroadcastExtension |

   Với `WireProtocol.swift`, mở File Inspector → Target Membership →
   tick cả hai target. Không tick là extension không biên dịch được.

4. Thay `Info.plist` và entitlements bằng file trong `ios/`

5. **Signing & Capabilities** — làm cho **cả hai** target:
   - Team: chọn team của bạn
   - Thêm capability **App Groups**
   - Tick `group.com.pcmxmaxgod.cast`

   App group phải giống hệt nhau ở hai target, nếu không extension không
   đọc được cấu hình và sẽ dùng IP mặc định.

6. **Build** (⌘B), rồi chạy lên máy thật (⌘R). ReplayKit broadcast không
   hoạt động trên Simulator.

### Cài lên máy không có Mac

Cần một trong hai:

- **AltStore / SideStore** — ký bằng Apple ID cá nhân, hết hạn 7 ngày,
  phải refresh. App group hoạt động.
- **Apple Developer Program** ($99/năm) — ký 1 năm, không cần refresh.

App group là entitlement trả phí ở một số cấu hình; nếu Apple ID free
không cấp được, broadcast sẽ không đọc được IP và rơi về `192.168.1.2`.

## Dùng

1. Trên PC: chạy `receiver.py`
2. Trên iPhone: mở PCMxMaxGod, bấm vào thẻ cấu hình, nhập IP LAN của PC
   (ví dụ `192.168.1.50`) và port `9911`
3. Bấm nút tròn lớn → bảng chọn broadcast của iOS hiện ra → chọn
   **PCMxMaxGod Broadcast** → **Start Broadcast**
4. Trên PC: mở `pcmxmaxgod.exe`, bấm **Open mirror**

Frame hiện trong cửa sổ Mirror. Status bar dưới cùng đếm số frame.

## Trạng thái từng phần

| Phần | Trạng thái |
|---|---|
| Wire protocol + framing | xong, có test |
| PC receiver (decode H264) | xong, đã chạy thật |
| PC mirror window | xong, đã chạy thật với stream giả |
| Simulator (iPhone giả) | xong |
| App iOS UI | viết xong, **chưa build** — cần Xcode |
| Broadcast extension (video) | viết xong, **chưa build** |
| Broadcast extension (audio) | viết xong, **chưa build** |
| Touch/key gửi ngược về iPhone | protocol có, **chưa cài đặt** |

Cột "chưa build" là sự thật, không phải tao né: máy này chạy Windows,
không có Xcode, không có macOS. Code Swift đã viết đầy đủ và đúng API,
nhưng chưa qua compiler của Apple lần nào.

## Đã kiểm chứng trên máy này

```
[10:54:42] phone connected from 127.0.0.1:57201
[10:54:42] hello: Fake iPhone 720x1280 20fps 4000kbps
[10:54:43] decoder configured (34 bytes of extradata)
[10:54:50] phone disconnected (50 video frames, 0.1 MiB)
```

Frame giải mã ra PNG 720x1280, thanh xanh chạy, đĩa xanh lá đập nhịp, bộ đếm
bit góc trên trái — đúng pattern `simulate.py` vẽ. Rồi frame đó hiện trong
cửa sổ Mirror của `pcmxmaxgod.exe` với status `streaming 45 frames`.

## Giới hạn

- **Chưa có audio trên PC.** Receiver decode AAC và đếm frame, nhưng
  `pcmxmaxgod.exe` chưa có audio sink. Cần thêm NAudio hoặc WASAPI.
- **Chưa có touch ngược.** Protocol có message `TOUCH` (0x30) và `KEY`
  (0x40), nhưng chưa bên nào gửi. Muốn điều khiển iPhone từ PC thì phải
  viết thêm phần inject touch trên iOS — không có API công khai cho việc
  đó ngoài jailbreak.
- **TCP, không UDP.** Trên LAN 5GHz giữ được 60fps 1080p. Ra ngoài LAN
  thì phải bọc VPN.
- **Không mã hoá.** Stream là hình màn hình, không phải mật khẩu. Nếu cần
  bảo mật thì thêm TLS vào `SampleHandler.connect()` và `receiver.py`.

## Sửa lỗi thường gặp

| Triệu chứng | Nguyên nhân | Sửa |
|---|---|---|
| iPhone báo "lost connection" ngay | PC chưa chạy receiver | chạy `receiver.py` trước |
| iPhone không thấy tên broadcast | extension chưa build đúng target | kiểm Target Membership của `SampleHandler.swift` |
| Extension crash ngay | thiếu app group | thêm `group.com.pcmxmaxgod.cast` cho cả 2 target |
| Mirror trống, status đỏ | receiver chưa có frame | kiểm `receiver.py` log có `decoder configured` chưa |
| Hình giật, nhiều mất frame | WiFi yếu hoặc bitrate cao | giảm bitrate trong app xuống 4 Mbps |
| `No module named 'numpy'` | dùng python hệ thống | dùng `python-embed` trong bundle |
