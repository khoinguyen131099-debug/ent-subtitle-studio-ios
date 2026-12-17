# ENT Subtitle Studio cho iPad và iPhone

Bản iOS của ENT Subtitle Studio V5.0 (bản Windows), đủ 4 tab như bản Windows:

**1. Lấy phụ đề**
- Lấy phụ đề từ video hoặc tệp âm thanh bằng CapCut online (miễn phí, cần mạng) hoặc nhận dạng ngay trên iPad (Apple).
- Chia phụ đề theo số ký tự, số dòng, độ dài và chỗ ngắt lặng như bản Windows.
- Lấy phụ đề có sẵn trong project CapCut/Jianying: chép tệp `draft_content.json` từ máy tính sang iPad rồi bấm **Mở project CapCut**.
- Xem video kèm phụ đề vừa lấy, sửa chữ từng câu, lưu `.srt`, hoặc mở thẳng ở bước 2 để dịch.

**2. Dịch SRT**
- Nhập file `.srt`, tự nhận bảng mã (UTF-8, UTF-16, cp1258, cp1252…), mở lại với bảng mã khác.
- Dịch bằng Google Gemini, OpenAI, Anthropic hoặc máy chủ tương thích OpenAI; nhiều khóa API chạy song song.
- Thuật ngữ theo chủ đề (Mũi xoang, Tai có sẵn), Prompt dịch chung và riêng từng file, AI soạn đề xuất prompt.
- Kiểm tra từng dòng như bản Windows: dòng có vấn đề được đánh dấu "Cần xem lại", dòng hỏng thành "Lỗi".
- Sửa tay từng dòng, hoàn tác, tìm kiếm, đi tới dòng cần xem lại / dòng lỗi / chưa dịch.
- Xem cùng video, phụ đề hiện đè lên video.
- Xuất SRT giữ nguyên ID, thời gian, cách xuống dòng và (nếu muốn) bảng mã gốc.
- Lưu / mở dự án (`.entproj`), tự lưu phiên đang làm.

**3. Giọng đọc**
- Đọc bản dịch thành giọng tiếng Việt khớp mốc phụ đề bằng **Piper chạy ngay trên iPad** như bản Windows (không cần mạng, nhập thêm được giọng `.onnx`), hoặc giọng phụ: giọng có sẵn của iPad, Google TTS (khóa API của bạn), CapCut online.
- Đọc số, ngày giờ, phân số, đơn vị đo và từ y khoa thành chữ; tự sửa từ đệm và cách đọc riêng (nút **Quy tắc đọc**).
- Ba cách xếp câu như bản Windows: giữ tốc độ tự nhiên, đọc nhanh hơn câu dài, hoặc **tăng tốc giọng + làm chậm nhẹ đoạn video** (câu nào cũng vào đúng lúc diễn giả nói; bước 4 tự làm chậm đúng các đoạn đó).
- Mục **Chỗ cần chỉnh** liệt kê câu bị lùi; nghe thử và sửa bản dịch từng câu ngay tại đây.

**4. Xuất video**
- Ghép video + âm gốc (vặn nhỏ, tự giảm thêm khi có giọng) + giọng đọc + nhạc nền.
- In phụ đề tiếng Việt lên hình: cỡ chữ, màu, viền hoặc nền hộp, vị trí trên/giữa/dưới.
- Lưu MP4 (giữ cỡ gốc, 1080p hoặc 720p), kèm file SRT, và nếu muốn lưu vào ứng dụng Ảnh.

**Người mới bắt đầu:** đọc `HUONG-DAN-CAI-DAT.md` (hướng dẫn cài từng bước, từ tạo tài khoản GitHub tới cài lại mỗi 7 ngày và xử lý lỗi). Phần 1 và 2 dưới đây là bản tóm tắt.

Yêu cầu: iPad hoặc iPhone chạy **iOS/iPadOS 16 trở lên** (xem trong Cài đặt → Cài đặt chung → Giới thiệu).

---

## Phần 1. Dựng file cài đặt (.ipa) trên GitHub

Máy Mac của bạn không cần dùng. GitHub có máy Mac chạy sẵn và dựng app miễn phí cho kho riêng tư (có hạn mức phút mỗi tháng, đủ dùng cho việc này).

1. Đăng nhập https://github.com.
2. Bấm **+** (góc trên phải) → **New repository**.
   - Repository name: `ent-subtitle-studio-ios`
   - Chọn **Private**.
   - Bấm **Create repository**.
3. Trong kho vừa tạo, bấm **uploading an existing file**.
   - Giải nén `ENTSubtitleStudio-iOS-v5.zip` trên máy Windows.
   - Mở thư mục `ENTSubtitleStudio-iOS`, chọn **tất cả** bên trong (gồm cả thư mục `.github`) rồi kéo thả vào trang GitHub.
   - Nếu Windows ẩn thư mục `.github`: trong File Explorer bật **Xem → Hiện → Mục bị ẩn**.
   - Bấm **Commit changes**.
4. Kiểm tra trong kho có thư mục `.github/workflows/build-ipa.yml`. Nếu thiếu:
   - Bấm **Add file → Create new file**, gõ tên `.github/workflows/build-ipa.yml`.
   - Dán toàn bộ nội dung tệp cùng tên trong thư mục đã giải nén, rồi **Commit changes**.
5. Mở tab **Actions**. Nếu GitHub hỏi, bấm nút cho phép chạy workflow.
6. Chọn **Dựng file IPA** ở cột trái → **Run workflow** → **Run workflow**.
7. Chờ khoảng 10–20 phút tới khi có dấu ✓ xanh. Lần chạy tự tải thư viện cho giọng Piper (sherpa-onnx, espeak-ng-data) nên không cần tải tay.
8. Bấm vào lần chạy đó, kéo xuống mục **Artifacts**, tải **ENTSubtitleStudio-ipa** (tệp .zip), giải nén ra `ENTSubtitleStudio.ipa`.

Nếu lần chạy có dấu ✗ đỏ: tải artifact **xcodebuild-log** và gửi cho Claude để sửa.

Đã có kho từ bản trước: vào kho → **Add file → Upload files**, kéo thả lại toàn bộ nội dung thư mục mới (ghi đè tệp cũ) → **Commit changes**. Workflow tự chạy lại; nếu không, làm lại bước 6.

---

## Phần 2. Cài lên iPad bằng Sideloadly (trên Windows)

### Chuẩn bị (làm một lần)

1. Cài **iTunes** và **iCloud** bản tải trực tiếp từ trang của Apple (không dùng bản Microsoft Store). Sideloadly cần hai bản này.
2. Tải và cài **Sideloadly** từ https://sideloadly.io.
3. Nối iPad với máy tính bằng cáp. Trên iPad chọn **Tin cậy** máy tính này và nhập mật mã.

### Cài app

1. Mở Sideloadly. Ô thiết bị phải hiện tên iPad của bạn.
2. Kéo `ENTSubtitleStudio.ipa` vào ô bên trái.
3. Ô **Apple account**: nhập Apple ID (có thể dùng một Apple ID phụ, miễn phí).
4. Bấm **Start**, nhập mật khẩu Apple ID và mã xác minh 2 bước nếu được hỏi.
5. Chờ tới khi Sideloadly báo **Done**.

### Bật quyền trên iPad (lần đầu)

1. **Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển** → bật, khởi động lại iPad, rồi xác nhận **Bật**.
2. **Cài đặt → Cài đặt chung → VPN & Quản lý thiết bị** → chọn Apple ID của bạn → **Tin cậy**.
3. Mở app **ENT Subtitle Studio** trên màn hình chính.

### Gia hạn mỗi 7 ngày

Với Apple ID miễn phí, app chạy được 7 ngày. Hết hạn thì app không mở được nhưng dữ liệu vẫn còn.

- Cắm iPad, mở Sideloadly, kéo lại đúng tệp `.ipa` và bấm **Start**. Dữ liệu, khóa API và thuật ngữ được giữ nguyên.
- Apple ID miễn phí cài được tối đa 3 app tự cài cùng lúc.

---

## Phần 3. Dùng app

Thư mục của app hiện trong app **Tệp → Trên iPad → ENT Subtitle Studio**: `Giọng đọc`, `Xuất video`, `Thuat ngu` (thuật ngữ dạng JSON).

Giữ app mở khi đang chạy việc dài (dịch, lấy phụ đề, tạo giọng, xuất video). iPadOS chỉ cho app chạy nền thêm khoảng 30 giây. Đổi qua lại giữa các tab thì việc đang chạy vẫn tiếp tục.

### 1. Lấy phụ đề
1. **Chọn video/audio** từ app Tệp, iCloud Drive hoặc USB.
2. Khung **Nguồn** (trên iPhone bấm **Cài đặt**):
   - **CapCut online**: chọn ngôn ngữ video. App hỏi lại trước khi gửi âm thanh lên CapCut.
   - **Nhận dạng trên máy**: chọn ngôn ngữ, bật **Chỉ nhận dạng trên máy** nếu iPad có gói ngôn ngữ đó; lần đầu iPad hỏi quyền nhận dạng giọng nói. Có thể chọn chủ đề thuật ngữ để nhận đúng từ chuyên môn hơn.
3. **Bắt đầu lấy SRT** (hoặc **Mở project CapCut** để lấy phụ đề đã có trong project CapCut). Chạm một câu để nhảy video tới đó; bút chì để sửa chữ.
4. **Mở ở bước 2 để dịch**, hoặc **Lưu file SRT**.

### 2. Dịch SRT
1. **Cài đặt → Khóa API…**: thêm khóa Gemini / OpenAI / Anthropic. Khóa được cất trong Keychain của iPad.
2. **Nhập phụ đề**: chọn file `.srt` (hoặc mở từ bước 1).
3. Khung **Cài đặt dịch**: chọn nhà cung cấp, model, thuật ngữ → **Bắt đầu dịch**.
4. Chạm một dòng để xem và sửa bản dịch. Thanh **Đi đến** giúp nhảy tới dòng cần xem lại, dòng lỗi, dòng chưa dịch.
5. **Xuất phụ đề** để lưu file `<tên gốc>.vi.srt`. Nếu bị gián đoạn, bấm **Bắt đầu dịch** lần nữa, app dịch tiếp các dòng còn lại.

### 3. Giọng đọc
1. Chọn giọng:
   - **Piper** (mặc định, giống bản Windows): miễn phí, không cần mạng. Lần đầu cần có giọng. Cách nhanh: bấm **Tải giọng Ban Mai** hoặc **Tải giọng Chiều Thanh** (khoảng 64 MB, cần mạng một lần). Hoặc nhập tay:
     1. Trên máy Windows, mở thư mục của bản Windows → `data\models\piper`, chép hai tệp `vi_VN-chieuthanh-medium.onnx` và `vi_VN-chieuthanh-medium.onnx.json` sang iPad (iCloud Drive, Google Drive, hoặc cắm cáp rồi kéo vào app Tệp).
     2. Trong app, khung **Giọng đọc** → **Piper** → **Nhập giọng Piper (.onnx + .onnx.json)** → chọn **cả hai tệp** cùng lúc.
     3. Muốn thêm giọng khác: nhập thêm cặp `.onnx` + `.onnx.json` cùng tên. Giọng nhiều người đọc có thêm ô **Người đọc**. Ô **Đọc diễn cảm hơn** giống tùy chọn của bản Windows.
   - **Giọng của iPad**: miễn phí, không cần mạng. Nếu chưa có giọng tiếng Việt: **Cài đặt → Trợ năng → Nội dung được đọc → Giọng nói → Tiếng Việt**, tải giọng (bản "Nâng cao" nghe tự nhiên hơn).
   - **Google TTS**: dán API key Google Cloud (đã bật Text-to-Speech API) → **Thêm** → **Tải danh sách giọng** → chọn giọng. Google cho một mức miễn phí mỗi tháng; app tự dừng khi chạm **Giới hạn ký tự / tháng** để tránh bị tính tiền.
   - **CapCut online**: miễn phí, cần mạng; app hỏi lại trước khi gửi chữ lên CapCut.
2. Chỉnh tốc độ, cách xếp câu dài, khoảng lặng sau câu, nối dòng bị chẻ giữa câu, bộ cách đọc từ y khoa.
   - Chọn **Tăng tốc giọng + làm chậm nhẹ đoạn video (khuyên dùng)** để giữ câu nào cũng khớp lời diễn giả: giọng đọc nhanh tối đa **Nhanh tối đa**, đoạn video giãn tối đa **Video giãn tối đa** (mặc định ×1,20). Nhật ký ghi số đoạn được làm chậm và video dài thêm bao nhiêu giây.
   - Ở bước 4, hình, âm gốc và phụ đề của các đoạn đó được làm chậm theo; tệp SRT xuất kèm cũng đổi mốc cho khớp. Khung xem trước ở bước 4 vẫn phát video gốc.
3. **Tạo giọng đọc**. Xong thì **Nghe cả rãnh**, xem **Chỗ cần chỉnh**, sửa câu (bút chì) rồi tạo lại: chỉ các câu đã sửa được đọc lại.
4. Tệp giọng lưu ở thư mục `Giọng đọc` (`<tên video>_giong.m4a`). **Sang bước 4** để ghép vào video.

### 4. Xuất video
1. Video lấy từ bước 1 (hoặc **Chọn video**). Giọng đọc lấy từ bước 3 (hoặc **Chọn tệp khác**). Có thể thêm **Nhạc nền**.
2. Khung **Âm thanh**: âm gốc (mặc định 15%), giọng đọc, nhạc nền, **Giảm âm gốc khi có giọng đọc**.
3. Khung **Phụ đề trên hình**: bật in phụ đề, chỉnh cỡ chữ, màu, viền hoặc nền hộp, vị trí. Khung xem trước hiện gần đúng như khi xuất.
4. **Xuất video**. Tệp `<tên video>_vi.mp4` (và `_vi.srt`) nằm ở thư mục `Xuất video`; bấm **Chia sẻ video** để gửi hoặc lưu đi nơi khác.

### 8. Tiếng Pháp
App học tiếng Pháp A1 (cùng nội dung với bản web french-a1) chạy ngay trong app, không cần mạng: **Leçon** 1 đến 19 kèm bản thu của sách, từ vựng, động từ, ngữ pháp, bài tập, sổ lỗi, tìm kiếm. Tiến độ lưu trên máy và giữ nguyên khi tắt app.

Trang đầu nền tối kiểu Netflix: thẻ lớn **Học tiếp** đưa thẳng tới bước đang dừng của Leçon vừa học, rồi các hàng trượt ngang **Đang học dở**, **Tất cả Leçon**, **Ngữ pháp**, **Động từ hay gặp** và ô **Luyện nhanh**. Chạm thẻ để mở bài; nút **‹ Trang chủ** để quay lại.
1. Lần đầu, bấm **Tải giọng** ở khung trên cùng để tải giọng Piper tiếng Pháp Siwis (khoảng 63 MB, cần mạng một lần). Sau đó nút **Nghe** đọc bằng giọng này; chưa tải thì dùng giọng tiếng Pháp của máy.
2. Đổi giọng hoặc tốc độ ở **Cài đặt** của trang học.
3. **Sao lưu** tiến độ ra tệp: tệp nằm ở **Tệp → ENT Subtitle Studio → Tiếng Pháp**.
4. Cập nhật nội dung từ kho french-a1: `bash scripts/lay-tieng-phap.sh <bản sao french-a1>` rồi dựng lại.

Bản dịch y khoa cần người có chuyên môn rà soát.

---

## Khác với bản Windows

- **CapCut (lấy phụ đề và giọng đọc)** dùng cách gọi không chính thức như bản Windows, nên có thể ngừng chạy khi CapCut thay đổi. Bản iPad gửi âm thanh dạng m4a (bản Windows dùng mp3).
- **Piper** chạy trên iPad bằng thư viện sherpa-onnx (cùng mô hình giọng như bản Windows), nhưng giọng phải nhập vào app một lần vì tệp mô hình lớn (khoảng 60 MB). Giọng có thể nghe hơi khác bản Windows ở vài chỗ do bộ đổi chữ ra âm vị không hoàn toàn giống.
- **Logo, làm mờ vùng, cắt khung, lật hình** ở bước 4 chưa có.
- Chế độ **làm chậm video** ghi nhịp vào tệp `<tệp giọng>.timing.json` cạnh tệp giọng, cùng kiểu với bản Windows. Nếu ở bước 4 bạn chọn một tệp giọng từ nơi khác, app chỉ làm chậm khi đọc được tệp nhịp đi kèm.
- Âm lượng tối đa 100% (bản Windows tới 400%). Không dùng card đồ họa NVIDIA; iPad tự dùng bộ mã hóa phần cứng.
- Project CapCut không tự tìm được như trên Windows: cần chép tệp `draft_content.json` của project (trên Windows ở `%LOCALAPPDATA%\CapCut\User Data\Projects\com.lveditor.draft\<tên project>`) sang iPad.

---

## Ghi chú kỹ thuật

- SwiftUI, iOS 16+, iPad và iPhone. Dự án Xcode được tạo bằng XcodeGen từ `project.yml`.
- `SRT/`: đọc/ghi SRT giữ đúng từng byte (port từ `subtitle/parser.py`, `exporter.py`, `validator.py`).
- `Translation/`: giao thức JSON theo `uid` + `src_echo`, chia batch theo token, kiểm tra bản dịch, nhà cung cấp AI (port từ `translator/`).
- `Capture/`: CapCut ASR (port từ `capcut_srt`) và nhận dạng của Apple (Speech). `Media/Cue.swift`: chia phụ đề (port `words_to_cues`).
- `Voice/TimeWarp.swift`: làm chậm video chọn lọc (port `timewarp.py`); bước 4 dùng `scaleTimeRange` của AVComposition thay `setpts`/`atempo` của ffmpeg.
- `Voice/`: chuẩn hóa chữ tiếng Việt (port `vn_text.py`), Piper qua sherpa-onnx (`PiperSpeech.swift`), 3 công cụ đọc phụ, ghép rãnh giọng (port `build_dub_track`).
- Giọng tải sẵn (`Voice/PiperCatalog.swift`): Ban Mai và Chiều Thanh, tải tệp `.onnx` + `.onnx.json` từ nhánh `web` của kho công khai lamnguyenvan1986/EPub-voices (ghim theo một bản cố định, kiểm tra MD5), rồi nhập như giọng tự chọn. Hai giọng thuộc nhóm NGHI-TTS; kho gốc không ghi rõ giấy phép, nên cân nhắc trước khi đăng video công khai.
- Piper: `scripts/fetch-sherpa.sh` tải sherpa-onnx 1.13.8 (bản cuối còn kèm espeak-ng), onnxruntime 1.28.2 và `espeak-ng-data` vào `Vendor/`. Khi nhập giọng, app tạo `tokens.txt` và thêm thông tin mô tả vào bản chép của mô hình, giống `add_meta_data.py` của sherpa-onnx.
- `Export/VideoRenderer.swift`: AVFoundation thay ffmpeg (AVMutableComposition, AVAudioMix, Core Image để in phụ đề).
- Mở trên máy Mac có Xcode: `brew install xcodegen && bash scripts/fetch-sherpa.sh && xcodegen generate && open ENTSubtitleStudio.xcodeproj`.
