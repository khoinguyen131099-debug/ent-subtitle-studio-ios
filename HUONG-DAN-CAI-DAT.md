# Hướng dẫn cài ENT Subtitle Studio lên iPad, từ A đến Z

Hướng dẫn này dành cho người chưa từng dùng GitHub hay Sideloadly. Làm lần lượt từng bước, không bỏ bước nào. Mỗi bước có hình minh họa: ô đỏ là chỗ cần bấm, số tròn đỏ là thứ tự bấm. Lần đầu mất khoảng 1 giờ; những lần sau chỉ mất vài phút.

Toàn bộ việc làm trên máy tính Windows và iPad. Không cần máy Mac.

Trong hướng dẫn, các tên dùng làm ví dụ là: tài khoản GitHub `nguyenent`, kho `ent-subtitle-studio-ios`, Apple ID phụ `nguyen.phu@icloud.com`. Bạn thay bằng tên của mình.

Hình GitHub, iPad và app là hình mô phỏng, giao diện thật có thể khác đôi chút. Hình Sideloadly là ảnh chụp thật từ trang sideloadly.io.

## Tóm tắt cả quá trình

1. GitHub (một trang web miễn phí) dựng mã nguồn thành tệp cài đặt `ENTSubtitleStudio.ipa`.
2. Sideloadly (một phần mềm trên Windows) chép tệp đó vào iPad, dùng Apple ID của bạn.
3. Trên iPad, bạn bật vài quyền để app mở được, rồi tải giọng đọc Piper (Ban Mai hoặc Chiều Thanh).
4. Cứ 7 ngày, cắm iPad vào máy tính và bấm cài lại một lần (Apple ID miễn phí chỉ cho app chạy 7 ngày).

## Bước 0. Chuẩn bị

- Máy tính Windows 10 hoặc 11, có mạng.
- iPad (hoặc iPhone) chạy iPadOS/iOS 16 trở lên, kèm cáp nối với máy tính.
- Một Apple ID. Nên dùng một Apple ID phụ (tạo miễn phí), ví dụ `nguyen.phu@icloud.com`, để không phải nhập mật khẩu Apple ID chính vào phần mềm bên ngoài.
- Một địa chỉ email để tạo tài khoản GitHub.
- Tệp `ENTSubtitleStudio-iOS-v5.zip` (gói mã nguồn Claude gửi bạn), lưu trong thư mục Downloads.

### Kiểm tra phiên bản iPad

1. Trên iPad mở **Cài đặt → Cài đặt chung → Giới thiệu**.
2. Xem dòng **Phiên bản iPadOS** (hoặc **Phiên bản phần mềm**). Số đầu phải từ **16** trở lên.
   - Ví dụ: `17.5.1` là được. `15.7` là không được.
3. Nếu thấp hơn 16: vào **Cài đặt → Cài đặt chung → Cập nhật phần mềm** để cập nhật. Nếu iPad không cập nhật lên 16 được thì app không chạy trên máy đó.

![Kiểm tra phiên bản iPadOS](huong-dan-hinh/h01-ipad-phien-ban.png)

## Bước 1. Tạo tài khoản GitHub

Bỏ qua bước này nếu bạn đã có tài khoản.

1. Mở trình duyệt, gõ vào ô địa chỉ: `github.com/signup`, bấm Enter.
2. Ô **Email**: email bạn dùng hằng ngày.
3. Ô **Password**: ít nhất 15 ký tự, hoặc ít nhất 8 ký tự có cả số và chữ thường.
4. Ô **Username**: viết liền, không dấu, ví dụ `nguyenent`. Nếu GitHub báo tên đã có người dùng, thêm số, ví dụ `nguyenent2026`.
5. Bấm **Continue**, làm câu đố xác minh mà trang hiện ra.
6. Mở hộp thư, lấy mã xác minh GitHub gửi về và nhập vào trang.
7. Nếu GitHub hỏi gói dịch vụ, chọn **Free** (miễn phí).

![Đăng ký tài khoản GitHub](huong-dan-hinh/h02-github-dang-ky.png)

## Bước 2. Tạo kho riêng tư

"Kho" (repository) là một thư mục trên GitHub chứa mã nguồn. Kho riêng tư thì chỉ bạn xem được.

1. Đăng nhập GitHub. Bấm dấu **+** ở góc trên bên phải (1) → **New repository** (2).
2. Ô **Repository name** (3): gõ đúng `ent-subtitle-studio-ios`. Dưới ô hiện dòng xanh "is available" là được.
3. Chọn **Private** (4).
4. Các ô còn lại để nguyên, không tích **Add a README file**. Bấm nút xanh **Create repository** (5).

Kết quả: địa chỉ trang đổi thành `github.com/nguyenent/ent-subtitle-studio-ios`, trang có khung xanh "Quick setup".

![Tạo kho riêng tư](huong-dan-hinh/h03-github-tao-kho.png)

## Bước 3. Đưa mã nguồn lên kho

1. Trên Windows, mở thư mục **Downloads**, bấm chuột phải vào `ENTSubtitleStudio-iOS-v5.zip` → **Extract All** (Giải nén tất cả) → **Extract**.
2. Mở thư mục `ENTSubtitleStudio-iOS-v5` vừa giải nén, rồi mở tiếp thư mục `ENTSubtitleStudio-iOS` bên trong. Bạn sẽ thấy: `.github`, `ENTSubtitleStudio`, `huong-dan-hinh`, `scripts`, `.gitignore`, `HUONG-DAN-CAI-DAT.md`, `project.yml`, `README.md`.

![Giải nén và mở đúng thư mục](huong-dan-hinh/h04-giai-nen.png)

3. Quay lại trang kho trên GitHub, bấm dòng chữ xanh **uploading an existing file** (trong câu "Get started by creating a new file or uploading an existing file").

![Kho trống, bấm uploading an existing file](huong-dan-hinh/h05-github-kho-trong.png)

4. Trong thư mục `ENTSubtitleStudio-iOS`, bấm **Ctrl + A** để chọn tất cả, rồi kéo thả cả khối vào khung "Drag files here…" trên trang GitHub.
5. Chờ GitHub tải hết: danh sách tệp hiện ra phía dưới khung. Kéo xuống dưới cùng, ô chữ để nguyên "Add files via upload", bấm **Commit changes**.

![Kéo thả tệp và bấm Commit changes](huong-dan-hinh/h06-github-keo-tha.png)

6. Kiểm tra: trên trang kho phải thấy thư mục `.github`. Bấm vào nó, phải thấy `workflows`, bên trong có tệp `build-ipa.yml`.
   - Nếu thiếu: bấm **Add file → Create new file**, gõ tên đúng `.github/workflows/build-ipa.yml`, mở tệp cùng tên trên máy bằng Notepad, chép toàn bộ nội dung dán vào, rồi bấm **Commit changes**.

## Bước 4. Dựng tệp cài đặt (.ipa)

GitHub có máy Mac chạy sẵn, tự dựng app cho bạn.

1. Trên trang kho, bấm tab **Actions** ở thanh trên (1).
2. Nếu GitHub hỏi có cho chạy workflow không, bấm nút xanh **I understand my workflows, go ahead and enable them**.
3. Cột bên trái, bấm **Dựng file IPA** (2).
4. Bên phải bấm nút **Run workflow** (3), rồi bấm nút xanh **Run workflow** trong khung vừa mở (4). Ô **Branch** để nguyên `main`.

![Chạy Dựng file IPA](huong-dan-hinh/h07-github-actions.png)

5. Tải lại trang: một dòng mới "Dựng file IPA" hiện ra với vòng tròn vàng đang quay. Chờ khoảng 10–20 phút. Có thể đóng trình duyệt; GitHub vẫn chạy.
6. Khi dòng đó có dấu **✓ xanh**: bấm vào nó, kéo xuống mục **Artifacts**, bấm **ENTSubtitleStudio-ipa** để tải về.
7. Giải nén tệp vừa tải (`ENTSubtitleStudio-ipa.zip`), được `ENTSubtitleStudio.ipa`. Để tệp này ở màn hình Desktop cho dễ tìm.

![Tải tệp cài đặt ở mục Artifacts](huong-dan-hinh/h08-github-tai-ipa.png)

**Nếu có dấu ✗ đỏ:** mã chưa từng được dựng thử, nên lần đầu có thể lỗi. Bấm vào lần chạy đó, ở mục **Artifacts** tải **xcodebuild-log**, rồi gửi tệp đó cho Claude. Claude sửa mã và gửi gói mới; bạn làm lại Bước 3 (tải đè) và Bước 4.

GitHub miễn phí có hạn mức phút chạy mỗi tháng cho kho riêng tư, và máy Mac tốn phút nhiều hơn. Đủ cho vài lần dựng mỗi tháng; xem phần còn lại ở **Settings → Billing and plans** của tài khoản.

## Bước 5. Cài phần mềm trên Windows (một lần)

1. Gỡ iTunes và iCloud nếu bạn đã cài bản từ Microsoft Store (vào **Cài đặt → Ứng dụng**, tìm và gỡ). Sideloadly không chạy với bản Store.
2. Cài **iTunes** và **iCloud** bản tải trực tiếp từ trang của Apple (trang hướng dẫn của Sideloadly có sẵn đường dẫn tới đúng bản).
3. Vào **sideloadly.io**, bấm nút trắng **Windows** (không bấm nút tím "Download for macOS"). Tải được tệp cài đặt Sideloadly cho Windows.
4. Mở tệp đó, bấm **Next** đến **Finish** như cài phần mềm thường.
5. Khởi động lại máy tính.

![Tải Sideloadly cho Windows](huong-dan-hinh/h09-sideloadly-tai.png)

## Bước 6. Nối iPad và cài app

1. Mở khóa iPad, cắm cáp vào máy tính.
2. iPad hỏi **Tin cậy máy tính này?** → bấm **Tin cậy**, nhập mật mã iPad.

![iPad hỏi Tin cậy máy tính này](huong-dan-hinh/h11-ipad-tin-cay-may-tinh.png)

3. Mở **Sideloadly**. Ô **iDevice** (2) phải hiện tên iPad của bạn, ví dụ "iPad của Nguyên". Nếu trống, xem mục Lỗi thường gặp.
4. Kéo tệp `ENTSubtitleStudio.ipa` từ Desktop thả vào ô có chữ **IPA** bên trái (1).
5. Ô **Apple account** (3): gõ Apple ID, ví dụ `nguyen.phu@icloud.com`.
6. Bấm **Start** (4). Nhập mật khẩu Apple ID khi được hỏi. Nếu iPad hoặc iPhone hiện mã xác minh 6 số, nhập mã đó vào Sideloadly.
7. Chờ đến khi dòng trạng thái dưới cùng báo **Done**. Biểu tượng ENT Subtitle Studio xuất hiện trên iPad.

Ảnh dưới chụp bản Sideloadly cho macOS trên trang chủ; bản Windows có cùng các ô và nút.

![Các ô cần dùng trong Sideloadly](huong-dan-hinh/h10-sideloadly-cai.png)

## Bước 7. Cho phép app mở trên iPad (lần đầu)

1. Bật Chế độ nhà phát triển: **Cài đặt → Quyền riêng tư & Bảo mật** → kéo xuống cuối → **Chế độ nhà phát triển** → gạt công tắc sang xanh. iPad xin khởi động lại → bấm **Khởi động lại**. Sau khi mở lại, iPad hỏi lần nữa → bấm **Bật** và nhập mật mã.
   - Mục này chỉ hiện ra sau khi đã cài app ở Bước 6.

![Bật Chế độ nhà phát triển](huong-dan-hinh/h12-ipad-che-do-nha-phat-trien.png)

2. Tin cậy Apple ID: **Cài đặt → Cài đặt chung → VPN & Quản lý thiết bị** → chạm vào dòng mang Apple ID bạn dùng ở Bước 6 (ví dụ "Apple Development: nguyen.phu@icloud.com") → **Tin cậy** → **Tin cậy**.

![Tin cậy ứng dụng của Apple ID phụ](huong-dan-hinh/h13-ipad-tin-cay-ung-dung.png)

3. Ra màn hình chính, mở **ENT Subtitle Studio**.

## Bước 8. Tải giọng đọc Piper (Ban Mai)

Giọng Piper chạy ngay trên iPad, không cần mạng, giống bản Windows. Chỉ cần tải một lần.

**Cách nhanh (tải thẳng trong app, cần mạng một lần):**

1. Mở app, chuyển sang bước **3. Giọng đọc** (1), trong khung **Giọng đọc** chọn **Piper** (2).
2. Bấm **Tải giọng Ban Mai (khoảng 64 MB, cần mạng)** (3). Muốn giọng giống bản Windows thì bấm **Tải giọng Chiều Thanh**. Có thể tải cả hai.
3. Giữ app mở khoảng 1–3 phút. Khi khung **Tiến độ** báo "Đã nhập giọng Piper: vi_VN-banmai-medium" (4) là xong, giọng mới tự được chọn.

Sau lần tải này, giọng đọc không cần mạng nữa. Nút tải sẽ ẩn đi khi giọng đó đã có trong app. Đổi qua lại giữa các giọng ở ô **Giọng** trong khung Piper.

![Tải giọng Ban Mai trong app](huong-dan-hinh/h14-app-tai-giong-ban-mai.png)

**Cách thủ công (chép tệp từ máy Windows):**

1. Chép hai tệp `.onnx` và `.onnx.json` cùng tên (ví dụ `vi_VN-chieuthanh-medium.onnx` và `vi_VN-chieuthanh-medium.onnx.json` trong thư mục `data\models\piper` của bản Windows) sang iPad:
   - Tải hai tệp lên **iCloud Drive** (trang icloud.com) hoặc **Google Drive** trên máy tính, rồi trên iPad mở app **Tệp** và tải về **Trên iPad**; hoặc
   - Khi iPad đang cắm cáp, mở iTunes → biểu tượng iPad → **Chia sẻ tệp** → chọn **ENT Subtitle Studio** → kéo hai tệp vào.
2. Trong app, khung **Giọng đọc** → **Piper** → bấm **Nhập giọng Piper (.onnx + .onnx.json)**.
3. Chạm chọn **cả hai tệp** (bấm **Chọn** ở góc trên rồi chạm từng tệp), rồi bấm **Mở**.

## Bước 9. Dùng thử lần đầu

Ví dụ với một video mổ tai dài 3 phút:

1. **1. Lấy phụ đề**: bấm **Chọn video/audio**, chọn video, chọn nguồn nhận dạng, bấm **Bắt đầu lấy SRT**. Kết quả: danh sách câu phụ đề tiếng Anh có mốc thời gian.
2. **2. Dịch SRT**: lần đầu bấm **Khóa API…**, dán khóa (Gemini, OpenAI hoặc Anthropic), rồi bấm **Bắt đầu dịch**. Kết quả: mỗi câu có bản tiếng Việt.
3. **3. Giọng đọc**: chọn Piper, giọng `vi_VN-banmai-medium`, cách xếp câu "Tăng tốc giọng + làm chậm nhẹ đoạn video (khuyên dùng)", bấm **Tạo giọng đọc**.
4. **4. Xuất video**: chỉnh âm lượng và phụ đề, bấm **Xuất video**. Kết quả: video lồng tiếng tiếng Việt có phụ đề.

Giữ app mở khi đang chạy việc dài. iPad chỉ cho app chạy nền thêm khoảng 30 giây.

Tệp làm ra nằm trong app **Tệp → Trên iPad → ENT Subtitle Studio**.

## Bước 10. Cài lại mỗi 7 ngày

Với Apple ID miễn phí, app chỉ mở được trong 7 ngày kể từ lần cài. Hết hạn thì app báo không mở được, nhưng dữ liệu vẫn còn nguyên.

1. Cắm iPad vào máy tính, mở Sideloadly.
2. Kéo lại đúng tệp `ENTSubtitleStudio.ipa`, nhập cùng Apple ID, bấm **Start**.
3. Chờ **Done**. Dữ liệu, khóa API, giọng Piper và thuật ngữ vẫn giữ nguyên.

Ví dụ: cài ngày thứ Hai thì đặt nhắc lịch cài lại vào Chủ nhật tuần đó.

## Cập nhật khi có bản mới

1. Giải nén gói mới. Trên trang kho GitHub bấm **Add file → Upload files**, kéo thả toàn bộ nội dung thư mục mới vào (tệp cũ bị ghi đè), bấm **Commit changes**.
2. GitHub tự dựng lại. Nếu không, làm lại Bước 4.
3. Tải tệp `.ipa` mới và cài như Bước 6. Dữ liệu trong app vẫn giữ nguyên.

## Lỗi thường gặp

- **Sideloadly không thấy iPad**: dùng cáp khác, cắm thẳng vào máy (không qua bộ chia), mở khóa iPad và bấm Tin cậy. Kiểm tra iTunes là bản tải từ trang Apple, không phải bản Store, rồi khởi động lại máy.
- **Sideloadly báo lỗi đăng nhập Apple ID**: kiểm tra lại mật khẩu; nếu tài khoản có xác minh 2 bước, nhập mã 6 số hiện trên thiết bị Apple của bạn. Thử lại sau vài phút nếu Apple tạm chặn.
- **Báo đã đạt giới hạn App ID** (maximum App ID limit): Apple ID miễn phí chỉ được tạo 10 App ID mỗi 7 ngày và cài tối đa 3 app tự cài cùng lúc. Gỡ bớt app tự cài khác, hoặc chờ vài ngày, hoặc dùng Apple ID phụ khác.
- **Mở app thì báo "Nhà phát triển không được tin cậy"**: làm lại Bước 7 mục 2.
- **Không thấy mục Chế độ nhà phát triển**: mục này chỉ hiện sau khi đã cài app bằng Sideloadly ít nhất một lần. Cài xong rồi vào lại.
- **App mở ra rồi tắt ngay**: thường là đã quá 7 ngày; cài lại như Bước 10. Nếu vừa cài mà vẫn tắt, chụp màn hình thông báo và gửi Claude.
- **Giọng Piper báo "chưa kèm thư viện Piper"**: lần dựng ở Bước 4 không tải được thư viện giọng. Tải **xcodebuild-log** hoặc chụp màn hình lần chạy và gửi Claude.
- **Tải giọng Ban Mai báo lỗi**: kiểm tra mạng rồi bấm tải lại. Nếu báo "mã kiểm tra không khớp", tệp tải về bị hỏng giữa chừng; bấm tải lại.
- **Nhập giọng báo thiếu tệp cấu hình**: phải chọn cùng lúc cả tệp `.onnx` và tệp `.onnx.json` cùng tên.
- **GitHub không có tab Actions hoặc không thấy "Dựng file IPA"**: thư mục `.github` chưa được tải lên. Làm lại Bước 3 mục 6.

## Lưu ý an toàn

- Sideloadly là phần mềm của bên thứ ba và cần mật khẩu Apple ID. Dùng Apple ID phụ để bảo vệ tài khoản chính.
- Giữ kho GitHub ở chế độ **Private**.
- Giọng Ban Mai và Chiều Thanh thuộc nhóm giọng cộng đồng NGHI-TTS; kho gốc không ghi rõ giấy phép, nên cân nhắc trước khi đăng video công khai.
- Bước Lấy phụ đề và Giọng đọc có tùy chọn CapCut gửi dữ liệu lên mạng; với video có thông tin bệnh nhân, nên dùng nhận dạng trên máy và giọng Piper.
- Bản dịch y khoa cần người có chuyên môn rà soát.
