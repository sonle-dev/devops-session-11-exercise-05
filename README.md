# Bài 5: API Gateway (Spring Cloud) vs Reverse Proxy (Nginx)

* **Môn học:** [BE-105] DevOps
* **Session:** 11 - Reverse proxy với Nginx trong môi trường production
* **Học viên:** sonledev

> *"Đã có Spring Cloud Gateway gom API rồi, sao phải tốn tài nguyên chạy thêm Nginx phía trước? Bỏ Nginx đi, mở cổng 80 cho Spring Gateway luôn!"*

## 1. Kết luận

**Không nên bỏ Nginx.** Hai thành phần cùng biết chuyển tiếp request nên trông giống nhau, nhưng trả lời hai câu hỏi khác nhau:

* **Nginx:** kết nối này có được phép vào hệ thống không, và có thể trả lời ngay mà không cần đến ứng dụng không?
* **Spring Cloud Gateway:** người dùng này là ai, được gọi API nào, và service nào sẽ xử lý?

Nginx giống bảo vệ ở cổng tòa nhà, Spring Cloud Gateway giống lễ tân bên trong. Lễ tân giỏi không có nghĩa là nên bỏ bảo vệ.

## 2. Bạn dev đúng ở đâu?

* Spring Cloud Gateway **có thể** tự nhận HTTPS, trả file tĩnh và giới hạn request.
* Thêm một lớp là thêm một thứ phải cấu hình, theo dõi và có thể hỏng.
* Với bản demo hoặc hệ thống nội bộ ít người dùng, chỉ chạy Gateway là chấp nhận được.

Nhưng đây là website thương mại điện tử mở ra Internet. "Làm được" không có nghĩa là "nên làm ở đó".

## 3. Thế mạnh của Nginx: rìa mạng (edge)

**Phục vụ file tĩnh.** Phần lớn request khi mở một trang là HTML, JS, CSS, ảnh. Nginx viết bằng C, đọc file và gửi thẳng ra mạng với rất ít bộ nhớ. Đưa các request này qua JVM là dùng tài nguyên đắt cho việc đơn giản nhất.

**SSL termination.** Nginx giải mã HTTPS tại một nơi. Certbot tự gia hạn chứng chỉ rồi reload mà không ngắt khách. Các service phía sau không cần giữ khóa bí mật.

**Chặn request xấu từ sớm.** `limit_req`, `limit_conn`, giới hạn kích thước body, timeout với client gửi chậm (kiểu tấn công Slowloris) loại bỏ request xấu **trước khi** nó chiếm tài nguyên của Java.

Cần nói đúng mức: Nginx giảm được tấn công ở tầng ứng dụng và kết nối, nhưng **không chặn được DDoS làm nghẽn đường truyền**. Loại đó cần Cloudflare hoặc dịch vụ chống DDoS của nhà cung cấp, đặt trước cả Nginx.

**Thu hẹp bề mặt tấn công.** Chỉ Nginx mở ra Internet. Gateway, Eureka, các service và database nằm trong mạng nội bộ. Ngoài ra trên Linux, port dưới 1024 mặc định cần quyền đặc biệt; mở cổng 80 cho Spring dễ dẫn đến việc chạy cả ứng dụng Java bằng `root`.

**Điểm tựa khi Gateway gặp sự cố.** Khi Gateway khởi động lại, Nginx vẫn trả được giao diện và trang bảo trì, hoặc chuyển sang instance Gateway khác.

## 4. Thế mạnh của Spring Cloud Gateway: logic ứng dụng

**Bảo mật JWT.** Gateway kiểm tra chữ ký, thời hạn, quyền trong token bằng Spring Security, rồi mới cho request đi tiếp. Nginx bản mã nguồn mở không có sẵn việc xác thực JWT.

**Tích hợp Eureka.** Với `lb://order-service`, Gateway tự biết hiện có bao nhiêu instance và ở đâu. Service tăng giảm liên tục cũng không phải sửa cấu hình. Nginx mã nguồn mở không đọc được Eureka; danh sách `upstream` phải tự cập nhật.

**Filter nghiệp vụ.** Viết bằng Java, dùng chung thư viện và cách kiểm thử với các service: thêm mã người dùng vào header, circuit breaker với Resilience4j, giới hạn request theo **tài khoản hoặc gói dịch vụ** thay vì chỉ theo IP, định tuyến theo phiên bản API.

## 5. Bảng so sánh

| Tiêu chí | Nginx | Spring Cloud Gateway |
| :--- | :--- | :--- |
| Vị trí phù hợp | Rìa mạng, tiếp xúc Internet | Bên trong, trước các microservice |
| Nền tảng | C, hướng sự kiện, ít bộ nhớ | Java trên JVM, tốn bộ nhớ hơn |
| File tĩnh | Rất tốt | Làm được nhưng lãng phí |
| SSL termination | Rất tốt, đi cùng Certbot | Làm được, quản lý chứng chỉ phiền hơn |
| Rate limit | Theo IP, chặn từ sớm | Theo người dùng, API key (thường dùng Redis) |
| Xác thực JWT | Bản mã nguồn mở không có sẵn | Có, qua Spring Security |
| Service discovery | Không tích hợp Eureka | Có, `lb://ten-service` |
| Logic nghiệp vụ | Hạn chế | Linh hoạt, viết bằng Java |
| Đổi cấu hình | `nginx -t` rồi `reload`, không gián đoạn | Thường phải build và deploy lại |

Hai loại rate limit **bổ sung** cho nhau: Nginx chặn một IP gọi ồ ạt, Gateway chặn một tài khoản vượt hạn mức dù đổi nhiều IP.

## 6. Luồng dữ liệu chuẩn

```mermaid
flowchart TD
    C[Client: trình duyệt / mobile] -->|HTTPS 443| N

    subgraph EDGE[Rìa mạng - mở ra Internet]
        N[Nginx<br/>SSL termination, rate limit theo IP, gzip]
        S[(File tĩnh React)]
        N -->|/ , /products, *.js, *.css| S
    end

    N -->|/api/ qua HTTP nội bộ| G

    subgraph PRIVATE[Mạng nội bộ - không mở ra ngoài]
        G[Spring Cloud Gateway :8080<br/>kiểm tra JWT, filter, định tuyến]
        E[Eureka Server]
        U[user-service]
        O[order-service]
        P[payment-service]
        D[(Database)]
        G <-.->|hỏi địa chỉ service| E
        G --> U & O & P
        U & O & P --> D
    end
```

Ví dụ với `POST https://my-ecommerce.com/api/orders`:

1. Client gửi request HTTPS đến Nginx.
2. Nginx giải mã, kiểm tra giới hạn request và kích thước body. Vượt mức thì trả lỗi ngay (`429`, `413`).
3. Nginx thấy `/api/` nên chuyển cho Gateway, kèm `X-Forwarded-For` và `X-Forwarded-Proto`.
4. Gateway kiểm tra JWT. Không hợp lệ thì trả `401`.
5. Gateway lấy địa chỉ `order-service` từ danh sách của Eureka, chọn một instance và chuyển tiếp.
6. Service xử lý, kết quả quay lại theo đường cũ: Service → Gateway → Nginx → Client.

Còn `GET /products` (giao diện React) dừng ở bước 2: Nginx trả file luôn, Gateway không phải làm gì.

(Trong sơ đồ, các service vẽ chung một database cho gọn; thực tế mỗi service nên có database riêng.)

## 7. Trả lời về "tốn tài nguyên"

Nginx thường chỉ dùng vài chục MB RAM trở xuống, còn một ứng dụng Spring thường cần vài trăm MB. Bỏ Nginx không tiết kiệm được bao nhiêu, mà đẩy thêm việc file tĩnh, mã hóa SSL và request rác sang JVM. Kết quả là có thể phải chạy thêm instance Gateway, tốn hơn phần đã tiết kiệm.

Độ trễ thêm khi hai thành phần ở cùng máy hoặc cùng mạng nội bộ thường rất nhỏ so với thời gian xử lý nghiệp vụ và truy vấn database.

## 8. Đề xuất cho nhóm

1. Giữ cả hai và **chia rõ trách nhiệm**, để hết trùng lặp tính năng: việc không cần biết người dùng là ai thì Nginx làm; việc cần biết thì Gateway làm.
2. Không viết logic nghiệp vụ trong Nginx, không phục vụ file tĩnh từ Gateway.
3. Chỉ mở port 80 và 443. Port 8080 của Gateway chỉ cho Nginx truy cập.
4. Gateway chỉ tin `X-Forwarded-For` khi request đến từ Nginx.

## 9. Cấu hình minh họa và kiểm tra

[`nginx-edge.conf`](nginx-edge.conf) thể hiện vai trò của Nginx trong sơ đồ: SSL, file tĩnh, rate limit và chuyển `/api/` cho Gateway. `./test.sh` chạy thử cấu hình này bằng Docker, kết quả thật nằm trong [`test-output.txt`](test-output.txt).

Trong bài kiểm tra, Gateway là **bản giả lập** và chứng chỉ là **tự ký**; chưa chạy Spring Cloud Gateway hay Eureka thật. Các con số về RAM ở mục 7 là mức thường gặp, không phải kết quả đo của bài này.
