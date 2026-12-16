# ML-KEM-1024 (FIPS 203) — Phần 1: `KeyGen` (Tạo khóa)

> **Tài liệu này thuộc bộ 3 file học ML-KEM-1024:**  
> [01 - KeyGen](ML-KEM-1024_01_KeyGen.md) | [02 - Encaps](ML-KEM-1024_02_Encaps.md) | [03 - Decaps](ML-KEM-1024_03_Decaps.md)  
> *Nguồn đối chiếu: FIPS 203 — Algorithm 13 (`K-PKE.KeyGen`), Algorithm 16 (`ML-KEM.KeyGen_internal`), Algorithm 19 (`ML-KEM.KeyGen`).*

---

## Tổng quan ML-KEM-1024 (FIPS 203)

### 0.1. Tham số cố định (FIPS 203 - ML-KEM-1024)
| Tham số | Giá trị | Ý nghĩa |
| :--- | :---: | :--- |
| n | 256 | Bậc đa thức trong vành R_q = ℤ_q[X]/(X²⁵⁶+1) |
| q | 3329 | Modulo số nguyên tố (q = 2⁸ · 13 + 1) |
| k | 4 | Kích thước ma trận A ∈ R_q⁴ˣ⁴ và vector s, e, t ∈ R_q⁴ |
| η₁, η₂ | 2, 2 | Tham số phân phối nhị thức tâm (`CBD`) cho nhiễu bí mật |
| dᵤ, dᵥ | 11, 5 | Số bit nén cho ciphertext u và v |
| `ek` size | 1568 bytes | 384 · k + 32 = 1536 + 32 |
| `dk` size | 3168 bytes | 768 · k + 96 = 3072 + 96 |
| `c` size | 1568 bytes | 32 · (dᵤ · k + dᵥ) = 32 · (44 + 5) |
| Shared key `K` | 32 bytes | Khóa chung 256-bit |

### 0.2. Kiến trúc 2 lớp
1. **K-PKE (CPA-secure Public Key Encryption):** Gồm `K-PKE.KeyGen`, `K-PKE.Encrypt`, `K-PKE.Decrypt`.
2. **ML-KEM (CCA-secure KEM):** Bọc quanh K-PKE bằng biến đổi **Fujisaki-Okamoto (FO)** với cơ chế *implicit rejection* (từ chối ngầm).

### 0.3. Các hàm mật mã nền (Symmetric Primitives)
- `G(x)` = `SHA3-512(x)` → 64 bytes (thường tách thành 2 nửa 32 bytes).
- `H(x)` = `SHA3-256(x)` → 32 bytes.
- `J(x)` = `SHAKE256(x, 32 bytes)` → 32 bytes (dùng cho khóa dự phòng khi giải mã lỗi).
- `PRF_eta(s, b)` = `SHAKE256(s || b, 64 * eta bytes)`.
- `XOF` = `SHAKE128`. Ô Â[i][j] ← `SampleNTT(ρ ‖ j ‖ i)`: byte 33 là cột `j`, byte 34 là hàng `i`.

### 0.4. Các thuật toán phụ trợ (Auxiliary Algorithms)
- `NTT` / `NTT^-1`: Biến đổi số học (Number Theoretic Transform) giúp nhân đa thức từ O(n²) xuống O(n log n).
- `MultiplyNTTs`: Nhân từng cặp bậc 1 trong miền NTT (vì X²⁵⁶+1 chỉ tách được đến 128 đa thức bậc 2 trên ℤ₃₃₂₉).
- `SampleNTT`: Lấy mẫu phân phối đều trên ℤ_q từ luồng byte của `XOF` (Rejection Sampling).
- `SamplePolyCBD_eta`: Lấy mẫu nhiễu theo phân phối nhị thức tâm (Centered Binomial Distribution) từ `PRF`.
- `Compress_d` / `Decompress_d`: Nén hệ số từ [0, q-1] về [0, 2ᵈ-1] và ngược lại (loại bỏ bit thấp ít quan trọng).
- `ByteEncode_d` / `ByteDecode_d`: Đóng gói/giải nén mảng 256 hệ số d-bit thành mảng 32d bytes.

---

## Phần 1: `KeyGen` (Tạo cặp khóa `ek`, `dk`)

> **Đầu vào:** Ngẫu nhiên d, z ∈ 𝔹³²  
> **Đầu ra:** Khóa công khai `ek` (1568 bytes), Khóa bí mật `dk` (3168 bytes)

### Các hành động nhỏ bên trong `ML-KEM.KeyGen`:
1. **Sinh seed ngẫu nhiên:** Tạo d, z ← 𝔹³² (hoặc nhận vào ở `KeyGen_internal`).
2. **Mở rộng seed (`K-PKE.KeyGen`):**
   - Tính (ρ, σ) ← G(d ‖ k) (với k = 4, 1 byte `0x04`).
3. **Sinh ma trận công khai Â (4 × 4 đa thức):**
   - Với i, j ∈ {0, 1, 2, 3}: Â[i][j] ← SampleNTT(ρ ‖ j ‖ i).
4. **Sinh vector bí mật s và vector nhiễu e:**
   - Dùng `PRF_2(sigma, N)` với bộ đếm N = 0..3 cho s, và N = 4..7 cho e.
   - Chuyển thành đa thức bằng `SamplePolyCBD_2`.
5. **Biến đổi sang miền NTT:**
   - ŝ ← NTT(s), ê ← NTT(e).
6. **Tính khóa công khai trên miền NTT:**
   - t̂ ← Â ∘ ŝ + ê (nhân ma trận-vector bằng `MultiplyNTTs` rồi cộng).
7. **Đóng gói khóa K-PKE:**
   - `ek_PKE` ← ByteEncode₁₂(t̂) ‖ ρ (1536 + 32 = 1568 bytes).
   - `dk_PKE` ← ByteEncode₁₂(ŝ) (1536 bytes).
8. **Đóng gói khóa ML-KEM:**
   - `ek` ← `ek_PKE`
   - `dk` ← `dk_PKE` ‖ `ek` ‖ `H(ek)` ‖ `z` (1536 + 1568 + 32 + 32 = 3168 bytes).

### Giải thích chi tiết từng bước trong `KeyGen` (Tại sao & Làm như thế nào)

#### Bước 2: Mở rộng seed — (ρ, σ) ← G(d ‖ k)
- **Tại sao cần làm vậy?**
  - Ta chỉ có 1 seed ngẫu nhiên d (32 bytes), nhưng cần **2 nguồn ngẫu nhiên độc lập**: ρ (công khai, dùng để sinh ma trận A) và σ (bí mật, dùng để sinh vector s, e).
  - Dùng hàm băm một chiều `G` (`SHA3-512`) đảm bảo dù ρ được công khai trong `ek`, kẻ tấn công **không thể suy ngược ra d hay σ**.
  - Nối thêm 1 byte k = 0x04 (*domain separation* — mới có từ FIPS 203): đảm bảo cùng 1 seed d nhưng dùng cho ML-KEM-512 (k=2), 768 (k=3), và 1024 (k=4) sẽ sinh ra cặp khóa hoàn toàn khác nhau, tránh tái sử dụng khóa chéo tham số.
- **Làm như thế nào?**
  - Ghép mảng 32 bytes d với 1 byte `0x04` thành đầu vào 33 bytes.
  - Băm bằng `SHA3-512` ra **output là một chuỗi 64 bytes** (`out[0..63]`, tương ứng 512 bits = 8 lane 64-bit đầu tiên trích từ State của Keccak sau bước Squeeze).
  - **Cách chọn ρ, σ:** Cắt đôi trực tiếp chuỗi 64 bytes này (không qua tính toán thêm):
    - ρ = out[0:32] (**32 bytes đầu**, index `0` → `31`): dùng làm seed công khai sinh Â.
    - σ = out[32:64] (**32 bytes sau**, index `32` → `63`): dùng làm seed bí mật sinh s, e.
  - *Lưu ý:* Nhờ 24 vòng trộn phi tuyến của Keccak, 32 bytes đầu và 32 bytes sau độc lập thống kê với nhau — biết ρ không thể suy ra σ hay d.

##### Chi tiết hàm băm `SHA3-512` (hàm `G` trong ML-KEM)
Khác với SHA-2 (dùng cấu trúc Merkle-Damgård), **SHA3-512** (chuẩn NIST FIPS 202) hoạt động theo **cấu trúc Bọt biển (Sponge Construction)** dựa trên hàm hoán vị **Keccak-p[1600, 24]**.
- **Trạng thái nội bộ (State) & Tham số:**
  - **Kích thước trạng thái (b):** 1600 bits = 200 bytes, tổ chức thành mảng 5 × 5 × 64 bits (25 từ 64-bit, gọi là *lane*).
  - **Rate (r):** 576 bits = 72 bytes — phần trạng thái dùng để nhận dữ liệu đầu vào và xuất kết quả.
  - **Capacity (c):** 1024 bits = 128 bytes (c = 2 × 512) — phần trạng thái ẩn bên trong để đảm bảo mức an toàn mật mã, không bao giờ XOR trực tiếp với dữ liệu hay xuất ra ngoài.
- **Quy trình 3 giai đoạn:**
  1. **Đệm dữ liệu (Padding):** Gắn 2 bit phân tách miền `01` vào cuối thông điệp rồi áp dụng `pad10*1` để tổng độ dài là bội số của r = 72 bytes (ở mức byte: thêm `0x06`, các byte `0x00`, và `0x80` ở cuối block). Với `G(d || 0x04)` dài 33 bytes, toàn bộ nằm gọn trong **1 block 72-byte duy nhất**.
  2. **Hấp thụ (Absorbing):** Khởi tạo State 1600 bit `0`. Với từng block 72 bytes, XOR vào 72 bytes đầu của State rồi chạy hàm hoán vị **Keccak-p[1600, 24]** (24 vòng).
  3. **Vắt kết quả (Squeezing):** Lấy 512 bits (64 bytes) đầu tiên của State làm kết quả băm (chỉ đọc 1 lần vì 512 < r = 576).
- **Bên trong mỗi vòng của Keccak-p[1600, 24] (24 vòng giống nhau, khác hằng số vòng):**
  1. **θ (Theta):** XOR parity giữa các cột → khuếch tán bit.
  2. **ρ (Rho):** Xoay vòng trái từng lane 64-bit theo độ dịch khác nhau.
  3. **π (Pi):** Hoán vị vị trí 25 lane trong ma trận 5 × 5.
  4. **χ (Chi):** Bước **phi tuyến duy nhất**: A'[x, y] = A[x, y] ⊕ (¬ A[x+1, y] ∧ A[x+2, y]).
  5. **ι (Iota):** XOR hằng số vòng `RC[i]` vào lane (0, 0) để phá tính đối xứng giữa 24 vòng.

#### Bước 3: Sinh ma trận công khai Â ∈ R_q⁴ˣ⁴
- **Tại sao cần làm vậy?**
  - Trong bài toán **Module-LWE**, ma trận A là "nền công khai" của phương trình t = As + e. Nếu truyền nguyên ma trận A (4 × 4 = 16 đa thức × 384 bytes = 6144 bytes) thì khóa công khai sẽ quá lớn.
  - Thay vào đó, chỉ cần truyền ρ (32 bytes) để bên nhận (`Encaps`) tự tái tạo lại đúng ma trận A đó.
  - Sinh trực tiếp ở **miền NTT** (Â) vì phép phân bố đều trên R_q qua biến đổi tuyến tính NTT vẫn giữ nguyên phân bố đều — nhờ vậy tiết kiệm được 16 lần biến đổi `NTT` khi tạo khóa và mã hóa!
- **Làm như thế nào?**
  - **Bản chất "sinh trực tiếp ở miền NTT":**
    - Phép biến đổi `NTT` là một **song ánh (1-1)** từ 256 hệ số miền thường sang 256 hệ số miền NTT. Vì vậy, một đa thức phân bố đều ngẫu nhiên ở miền thường sau khi qua `NTT` cũng chỉ cho ra 256 hệ số phân bố đều ngẫu nhiên ở miền NTT.
    - Do đó, ta **không hề chạy hàm `NTT` ở bước này**: ta chỉ việc sinh ngẫu nhiên đều 256 số ∈ [0, 3328] và **gán thẳng chúng làm các hệ số trong miền NTT** của Â[i][j] (tức là ta coi Â[i][j] chính là NTT(A[i][j]) của một ma trận A ngầm định nào đó mà không cần tính A).
  - **Chi tiết thuật toán `SampleNTT(rho || j || i)` cho mỗi ô Â[i][j] (i, j ∈ {0, 1, 2, 3}):**
    1. **Khởi tạo luồng XOF (`SHAKE128`):**
       - **Input:** Đúng **34 bytes** gồm `rho || j || i` (`32 bytes` ρ + `1 byte` cột j ∈ {0..3} + `1 byte` hàng i ∈ {0..3}). *(Thứ tự `j` rồi `i` là quy ước cố định của FIPS 203. `Encaps` (K-PKE.Encrypt) sinh lại đúng cùng ma trận Â bằng cùng `rho || j || i`, sau đó dùng Âᵀ trong phép nhân, không đảo chỉ số khi sinh).*
       - **Output:** Vì `SHAKE128` là hàm XOF (*Extendable-Output Function*), đầu ra **không cố định độ dài** mà là một **luồng byte ngẫu nhiên kéo dài vô hạn**, được "vắt" (Squeeze) ra từng block **168 bytes** (`rate = 1344 bits`). Ta chỉ rút cho đến khi `SampleNTT` lọc đủ 256 hệ số thì dừng (trung bình cần ∼ 473 bytes, tức ≈ 3 block = 504 bytes).
    2. **Tại sao phải đọc 3 bytes tách làm 2 số?**
       - Mỗi hệ số ∈ [0, 3328] cần **12 bits** (2¹¹ = 2048 < 3329 ≤ 4096 = 2¹²).
       - 1 byte (8 bits) thì thiếu, 2 bytes (16 bits) thì thừa 4 bits lãng phí. Lấy **3 bytes (24 bits)** chia đôi sẽ vừa khít **2 số 12-bit**, không lãng phí bit nào!
       - Cụ thể với 3 bytes (b₀, b₁, b₂), byte ở giữa b₁ bị "cắt đôi" (4 bit thấp ghép với b₀, 4 bit cao ghép với b₂):
         - d₁ = b₀ + 256 · (b₁ mod 16)
         - d₂ = ⌊ b₁ / 16 ⌋ + 16 · b₂
    3. **Lọc bỏ (*Rejection Sampling*):**
       - Vì d₁, d₂ ∈ [0, 4095] mà hệ số hợp lệ chỉ nằm trong [0, 3328]:
         - Nếu d₁ < 3329 → **NHẬN** d₁ vào mảng; nếu d₁ ≥ 3329 → **VỨT BỎ**.
         - Nếu mảng chưa đủ 256 số và d₂ < 3329 → **NHẬN** d₂; ngược lại → **VỨT BỎ**.
       - *Ví dụ minh họa:* Rút được 3 bytes `b0 = 0x12`, `b1 = 0xF3`, `b2 = 0xDF`:
         - `d1` = `0x312` = `786` (< 3329) → **NHẬN `786`**.
         - `d2` = `0xDFF` = `3583` (≥ 3329) → **BỎ**.
       - *Tại sao phải vứt bỏ chứ không dùng `d % 3329`?* Hãy tưởng tượng bạn có xúc xắc 4 mặt `(0, 1, 2, 3)` nhưng muốn chọn ngẫu nhiên đều 3 số `(0, 1, 2)`. Nếu dùng `% 3`, số `3 % 3 = 0` làm số `0` có tới 2 cơ hội trúng (`0` và `3`), còn `1, 2` chỉ có 1 cơ hội → **bị lệch xác suất**. Cách công bằng duy nhất là: hễ tung ra `3` thì **lờ đi và tung lại**. Tương tự, 4096 không chia hết cho 3329, dùng `% 3329` sẽ làm các số `0..766` xuất hiện nhiều gấp đôi `767..3328`, gây hở thông tin mật mã.
    4. **Lặp lại:** Tiếp tục rút 3 bytes cho đến khi thu đủ **256 hệ số** (tỷ lệ nhận ≈ 81.3%, trung bình cần ∼ 473 bytes cho mỗi đa thức). Làm đủ cho cả 16 ô i, j ∈ {0..3}.
  - **Hình dung trực quan từ 1 seed ρ (32 bytes) → ma trận Â (4 × 4 đa thức):**
    - Mỗi ô Â[i][j] **không phải 1 con số**, mà là **1 đa thức gồm 256 hệ số** (mảng `int[256]`).
    - Để 16 ô khác nhau từ cùng một ρ, ta gắn thêm 2 byte tọa độ `(j, i)` vào sau ρ rồi chạy `SHAKE128` **16 lần độc lập**:
    ```text
    ρ (32B) ─┬─► SHAKE128(ρ || 0x00 || 0x00) ─► SampleNTT ─► Ô [0][0]: [c0, c1, ..., c255]
             ├─► SHAKE128(ρ || 0x01 || 0x00) ─► SampleNTT ─► Ô [0][1]: [c0, c1, ..., c255]
             ├─► ...
             └─► SHAKE128(ρ || 0x03 || 0x03) ─► SampleNTT ─► Ô [3][3]: [c0, c1, ..., c255]
    ```
    - Như vậy, với ma trận 4 × 4, ta thực hiện **16 lần `SHAKE128` + `SampleNTT` độc lập** (mỗi lần sinh ra **256 hệ số cho 1 ô**). Ghép 16 mảng 256 số này thành lưới 4 × 4, ta thu được ma trận Â hoàn chỉnh (tổng cộng 4 × 4 × 256 = 4096 hệ số ∈ [0, 3328]).

#### Bước 4: Sinh vector bí mật s và vector nhiễu e
- **Tại sao cần làm vậy?**
  - Bài toán LWE đòi hỏi s và e phải có **hệ số nhỏ** (tập trung quanh 0) để:
    1. Khi cộng vào As tạo ra t, nhiễu đủ lớn để che giấu s (khó giải ngược).
    2. Nhưng vẫn đủ nhỏ để ở bước `Decaps` khử được nhiễu và giải mã đúng thông điệp m.
  - Dùng phân phối nhị thức tâm (`CBD`) với η₁ = 2 (hệ số nằm trong {-2, -1, 0, 1, 2}) thay vì phân phối chuẩn (Gaussian) vì `CBD` cực kỳ dễ cài đặt, **chạy hằng thời gian** (không bị tấn công kênh kề thời gian - timing attack) và không cần số thực dấu phẩy động.
- **Làm như thế nào?**
  - **1. Input của Bước 4:**
    - Seed bí mật σ (**32 bytes**) lấy từ nửa sau của `G(d || 0x04)` ở Bước 2.
    - Bộ đếm `N` (**1 byte**): dùng `N = 0, 1, 2, 3` cho 4 đa thức của s, và `N = 4, 5, 6, 7` cho 4 đa thức của e.
    - **Tham số nhiễu η₁ = 2 (*eta-1*) là gì & tại sao bằng 2?**
      - **Ý nghĩa:** η₁ là **biên độ tối đa** của hệ số nhiễu (cũng là số bit trong mỗi nửa phép trừ ở `CBD`). Để tạo 1 hệ số, ta lấy tổng η₁ bit đầu trừ tổng η₁ bit sau ⟹ hệ số luôn nằm trong đoạn **[-η₁, +η₁]**. Với η₁ = 2, hệ số chỉ nhận 5 giá trị `{-2, -1, 0, 1, 2}` (so với `{-3..+3}` khi η₁ = 3 ở ML-KEM-512).
      - **Tại sao ML-KEM-1024 chọn η₁ = 2 (nhỏ hơn ML-KEM-512)?**
        1. *Giảm lỗi giải mã:* Khi k=4, phép nhân ma trận/vector cộng dồn 4 tích đa thức lại khiến nhiễu tổng hợp phình to. Giữ η₁ = 2 giúp nhiễu tổng hợp không vượt quá ngưỡng ⌊ q/4 ⌋ ≈ 832, giữ tỷ lệ giải mã lỗi cực thấp (≈ 2⁻¹⁷⁴).
        2. *Đã đủ mạnh nhờ số chiều lớn:* Ma trận 4 × 4 (1024 chiều) đã làm bài toán Module-LWE cực kỳ khó (đạt mức AES-256), không cần nới biên độ nhiễu lên ± 3.
        3. *Tối ưu tốc độ:* η₁ = 2 chỉ cần 128 bytes/đa thức (vừa khít 1 block `SHAKE256` 136 bytes).
  - **2. Các bước thực hiện (chạy 8 lần độc lập: 4 lần cho s, 4 lần cho e):**
    - **Hành động 4.1 (`PRF_2` bằng `SHAKE256`):**
      - **Input:** Đúng 2 thành phần ghép lại thành **33 bytes**: `sigma` (32 bytes) ‖ `N` (1 byte, từ `0x00` đến `0x07`), kèm tham số độ dài output cần lấy là **128 bytes**. *(Không cần thêm tham số nào khác).*
      - **Block size (`rate`) & Output:** `SHAKE256` có kích thước mỗi block là **136 bytes** (`rate = 1088 bits`, `capacity = 512 bits`). Vì ta chỉ cần **128 bytes** (= 64 × η₁ = 1024 bits < 136 bytes), `SHAKE256` chỉ cần chạy hoán vị Keccak **đúng 1 lần (1 block Squeeze duy nhất)**, lấy 128 bytes đầu và bỏ 8 bytes dư. *(Không cần lọc bỏ như `SampleNTT` nên luôn biết trước đúng 128 bytes).*
    - **Hành động 4.2 (`SamplePolyCBD_2`):**
      - Chia 1024 bits thành 256 nhóm, mỗi nhóm **4 bits** (tức mỗi byte tạo được 2 hệ số).
      - Với 4 bits (b₀, b₁, b₂, b₃) theo thứ tự bit thấp → bit cao:
        ```text
        x = b₀ + b₁,     y = b₂ + b₃ ⟹ hệ số = (x - y) mod 3329
        ```
      - Vì x, y ∈ {0, 1, 2}, hiệu x - y chỉ rơi vào 5 giá trị {-2, -1, 0, 1, 2} (tạo phân phối hình chuông tập trung quanh 0: `0` dễ trúng nhất 6/16, `±1` là 4/16, `±2` là 1/16).
  - **3. Output của Bước 4 (Định dạng của s và e):**
    - Thu được **2 vector cột** (s và e), mỗi vector gồm **4 đa thức** (s, e ∈ R_q⁴):
      - **1 lần `PRF_2` + `SamplePolyCBD_2`** dùng `128 bytes` (`1024 bits`) → sinh ra **1 đa thức** (`256 hệ số`).
      - **1 vector** (ví dụ s) gồm **4 đa thức** (`s[0], s[1], s[2], s[3]`) → cần chạy **4 lần** (`512 bytes`), cho ra mảng **`4 x 256 = 1024 hệ số/vector`** *(con số `1024 hệ số` này là `4 đa thức × 256`, vô tình trùng với `1024 bits` đầu vào của 1 đa thức ở trên)*.
    - Mỗi hệ số là số nguyên nằm trong {-2, -1, 0, 1, 2}, hay biểu diễn không dấu mod 3329 là **`{0, 1, 2, 3327, 3328}`** (thường lưu kiểu `int16` / `uint16`).
    - *Lưu ý:* Lúc này s và e đang ở **miền thường**, chưa biến đổi sang miền NTT.

- **So sánh hai sampler: `sample_cbd2` (Bước 4) và `sample_ntt` (Bước 3)**

  Cả hai đều biến luồng byte từ Keccak thành đa thức 256 hệ số, nhưng cho hai mục đích khác nhau: `sample_ntt` sinh **ma trận công khai Â**, `sample_cbd2` sinh **bí mật và nhiễu nhỏ**.

  | | `sample_ntt` (SampleNTT, Alg. 7) | `sample_cbd2` (SamplePolyCBD, η = 2, Alg. 8) |
  |---|---|---|
  | Dùng để sinh | Â (16 đa thức) | KeyGen: s, e (8 đa thức). Encrypt: y, e₁, e₂ (9 đa thức) |
  | Nguồn byte | SHAKE128(ρ ‖ j ‖ i), ρ công khai | SHAKE256(seed ‖ N), seed bí mật (σ hoặc r) |
  | Phân phối hệ số | Đều trên 0..3328 | Nhỏ quanh 0: −2..2 |
  | Cách làm | Cứ 3 byte tách 2 số 12 bit, bỏ số ≥ 3329 (lấy mẫu loại bỏ) | Cứ 4 bit ra 1 hệ số: (b₀ + b₁) − (b₂ + b₃) |
  | Lượng byte cần | Không cố định, trung bình khoảng 473 byte | Đúng 128 byte |
  | Thời gian chạy | Thay đổi (187..905 chu kỳ khi nguồn và đích không chặn) | Cố định 65 chu kỳ (khi Keccak không chặn) |
  | Kết quả thuộc miền | Được coi là đã ở miền NTT, nhân được ngay | Miền thường (s, e, y phải qua NTT; e₁, e₂ cộng sau NTT ngược) |
  | Đầu ra phần cứng | Luồng thẳng vào `poly_alu`, không lưu Â | Ghi vào một slot của `poly_mem` |

  - Tên "SampleNTT" **không** có nghĩa là khối này tính phép NTT. Nó chỉ sinh ra các số được coi là đã nằm trong miền NTT.
  - `sample_ntt` được phép có thời gian thay đổi vì chỉ phụ thuộc ρ, là giá trị công khai. `sample_cbd2` xử lý dữ liệu bí mật nên phải chạy thời gian cố định, nếu không có thể lộ bí mật qua kênh thời gian.

- **Tại sao CBD hiệu quả?**

  Cái cần có là nhiễu nhỏ, phân bố hình chuông quanh 0 (gần giống Gauss). CBD tạo ra nó chỉ bằng cách đếm bit.

  | Hệ số | −2 | −1 | 0 | 1 | 2 |
  |---|---|---|---|---|---|
  | CBD, η = 2 | 6,25% | 25% | 37,5% | 25% | 6,25% |
  | Gauss cùng phương sai (= 1), giá trị mật độ | 5,4% | 24% | 40% | 24% | 5,4% |

  1. **Phần cứng rất rẻ:** mỗi hệ số chỉ cần hai phép cộng 1 bit và một phép trừ nhỏ; không nhân, không bảng tra, không số thực. Lấy mẫu Gauss thì thường cần bảng xác suất hoặc phép tính phức tạp.
  2. **Không bỏ mẫu nào:** 4 bit ngẫu nhiên luôn cho đúng 1 hệ số, nên biết trước cần đúng 128 byte cho một đa thức.
  3. **Thời gian cố định:** không có rẽ nhánh hay vòng lặp phụ thuộc giá trị bí mật.
  4. **Dễ chạy song song:** các hệ số độc lập nhau. `sample_cbd2` ra 4 hệ số mỗi chu kỳ, 65 chu kỳ cho một đa thức (khi Keccak không chặn).
  5. **Vẫn an toàn:** CBD đủ gần phân phối Gauss để dùng thay trong ML-KEM.

#### Bước 5: Biến đổi s, e sang miền NTT
- **Tại sao cần làm vậy?**
  - Nhân hai đa thức bậc 255 thông thường mất O(n²) phép nhân. Chuyển sang miền NTT biến phép nhân đa thức (convolution) thành **phép nhân từng điểm (point-wise)** chỉ mất O(n log n) để biến đổi và O(n) để nhân.
  - Vì bước 3 đã sinh Â ở miền NTT sẵn rồi, nên s và e cũng phải đưa sang miền NTT để thực hiện phép tính ở bước 6.
- **Làm như thế nào?**
  - Áp dụng thuật toán **NTT** (biến đổi Cooley-Tukey theo các lũy thừa của ζ = 17 mod 3329) lên từng đa thức của s và e (8 đa thức) để thu được ŝ và ê.
  - **NTT trong ML-KEM khác gì NTT bình thường & tại sao?**
    1. **Chỉ chạy 7 tầng thay vì 8 tầng (*Incomplete NTT*):**
       - Với n = 256, NTT thông thường (khi q ≡ 1 (mod 512), ví dụ ML-DSA) chạy đủ log₂(256) = **8 tầng**, tách X²⁵⁶+1 thành 256 nhân tử bậc 1, nên nhân trong miền NTT chỉ là nhân 256 cặp số đơn lẻ.
       - Nhưng ML-KEM chọn q = 3329 (q - 1 = 3328 = 256 × 13). Vì q ≡ 1 (mod 256) nhưng **không ≡ 1 (mod 512)**, trong ℤ₃₃₂₉ chỉ tồn tại căn nguyên thủy bậc 256 (ζ = 17) mà **không tồn tại căn bậc 512**.
       - Hệ quả: X²⁵⁶ + 1 chỉ tách được tối đa thành **128 đa thức bậc 2** dạng (X² - ζ^(2br₇(k)+1)). Do đó NTT của ML-KEM dừng ở **7 tầng**, kết quả là 128 cặp hệ số bậc 1; khi nhân phải dùng `MultiplyNTTs` và khi biến đổi ngược (`NTT^-1`) thì chia chuẩn hóa cho 128⁻¹ mod 3329 = 3303 (thay vì 256⁻¹).
       - *Tại sao vẫn chọn q = 3329?* Vì 3329 nhỏ (12-bit), giúp **khóa và ciphertext gọn hơn rất nhiều** so với các số nguyên tố lớn ≡ 1 (mod 512).
    2. **Không cần bước tiền xử lý / hoán vị bit (*bit-reversal*) tách rời:**
       - Phép nhân trên R_q là nhân quay vòng âm (X²⁵⁶ ≡ -1). Thay vì nhân trước với ψⁱ rồi chạy NTT dương, ML-KEM gộp thẳng các lũy thừa ζ^(br₇(k)) vào ngay trong các bước cánh bướm (Cooley-Tukey cho `NTT` thuận, Gentleman-Sande cho `NTT^-1`). Kết quả đầu ra nằm sẵn ở thứ tự *bit-reversed* mà không cần đảo mảng.
  - **Con số `3329` là từ đâu ra?**
    - Để làm số modulo q tối ưu cho ML-KEM, q phải thỏa mãn đồng thời 3 điều kiện:
      1. **Là số nguyên tố** và chia hết dạng q = k · 256 + 1 (q ≡ 1 (mod 256)) để tồn tại căn nguyên thủy bậc 256 (ζ = 17) chạy được NTT 7 tầng.
      2. **Đủ lớn** để nhiễu không làm giải mã sai bit (giữ tỷ lệ lỗi cực thấp).
      3. **Càng nhỏ càng tốt (≤ 4096, vừa khít 12 bits)** để thu gọn tối đa kích thước khóa và ciphertext (ở Kyber Round 1 từng dùng q = 7681 tốn 13 bits, sang Round 2 tối ưu xuống 12 bits).
    - Khi tìm số nguyên tố dạng k · 256 + 1 quanh ngưỡng 12-bit: k = 13 cho ra **13 × 256 + 1 = 3329** — đây là **số nguyên tố** đạt cân bằng tốt nhất giữa kích thước 12-bit và tỷ lệ lỗi giải mã cực thấp.
  - **Cách chuyển 1 đa thức f = [f₀, …, f₂₅₅] sang miền NTT (Hiểu theo kiểu "7 lần quét mảng"):**
    - **Nói ngắn gọn:** NTT chỉ là **7 lần quét qua mảng 256 số** theo kiểu **tính tại chỗ (*in-place*)**: lấy giá trị ở 2 ô `f[j]` và `f[j + len]` đem cộng/trừ cánh bướm ra 2 số mới, rồi **lưu đè trực tiếp 2 số mới vào lại chính 2 ô `f[j]` và `f[j + len]` đó** (không cần tạo mảng mới cho từng tầng, giúp tiết kiệm tối đa bộ nhớ). Ở mỗi lần quét, khoảng cách `len` giảm đôi dần:
      - Lần quét 1: ghép 2 ô cách nhau **`128`** (`0` với `128`, `1` với `129`, ..., `127` với `255`)
      - Lần quét 2: ghép 2 ô cách nhau **`64`** (`0` với `64`, `1` với `65`, ...; `128` với `192`, ...)
      - Lần quét 3 → 6: khoảng cách giảm đôi dần **`32` → `16` → `8` → `4`**
      - Lần quét 7: ghép 2 ô cách nhau **`2`** (`0` với `2`, `1` với `3`; `4` với `6`, `5` với `7`; ...) → **XONG!**
    - *Hình dung bằng ví dụ thu nhỏ chỉ có **8 ô** `[x0, x1, x2, x3, x4, x5, x6, x7]` (chỉ cần 2 lần quét):*
      - **Quét 1 (cách 4 ô):** ghép `(x0, x4)`, `(x1, x5)`, `(x2, x6)`, `(x3, x7)` → chạy cánh bướm (dùng `zeta_1`), ghi đè vào chính các ô đó.
      - **Quét 2 (cách 2 ô):** ghép `(x0, x2)`, `(x1, x3)` (dùng `zeta_2`); và `(x4, x6)`, `(x5, x7)` (dùng `zeta_3`), ghi đè lại. **Dừng!** (Chừa lại các cặp liền kề `[x0,x1]`, `[x2,x3]`, `[x4,x5]`, `[x6,x7]`).
    - **Bên trong mỗi cặp ghép (Phép toán cánh bướm — *Butterfly*) chỉ có 3 phép tính:**
      - Lấy 2 số a = f[j], b = f[j + len] và tra sẵn 1 hằng số `zeta = zetas[k]` (bảng 128 hằng số tính sẵn từ 17^(br₇(k)) mod 3329, không phải tự tính lúc chạy):
        ```text
        a ──────►(+)──────► a_mới = (a + zeta * b) mod 3329
               ╳
        b ─►(×zeta)─►(-)──► b_mới = (a - zeta * b) mod 3329
        ```
      - *Ví dụ siêu nhỏ (4 số `[1, 2, 3, 4]`, 1 tầng `len = 2`, giả sử `zeta = 10`):*
        - Cặp `(f[0], f[2]) = (1, 3)` → t = 10 × 3 = 30 ⟹ `f[0] = 31`, `f[2] = (1 - 30) mod 3329 = 3300`.
        - Cặp `(f[1], f[3]) = (2, 4)` → t = 10 × 4 = 40 ⟹ `f[1] = 42`, `f[3] = (2 - 40) mod 3329 = 3291`.
    - Tổng cộng 1 lần `NTT` chỉ cần chạy 7 × 128 = **896 phép cánh bướm** là xong 1 đa thức 256 hệ số. Chạy đủ 8 lần cho 4 đa thức của s và 4 đa thức của e.

#### Bước 6: Tính khóa công khai t̂ = Â ∘ ŝ + ê
- **Tại sao cần làm vậy?**
  - Đây là cốt lõi tạo cặp khóa công khai/bí mật của Module-LWE: t̂ trông giống như ngẫu nhiên đều nếu không biết ŝ và ê, nhưng lại chứa thông tin liên kết toán học với ŝ để bên `Encaps` tạo bí mật chung mà chỉ chủ nhân ŝ mới giải được.
- **Làm như thế nào? (Chia làm 3 cấp độ từ ngoài vào trong)**
  1. **Cấp độ 1 — Nhân ma trận 4 × 4 với vector 4 × 1 (hàng × cột + nhiễu):**
     - Kết quả t̂ là **1 vector cột gồm 4 đa thức** (t̂[0], t̂[1], t̂[2], t̂[3]).
     - Với từng hàng i ∈ {0, 1, 2, 3}:
       ```text
       t̂[i] = (Â[i][0] ∘ ŝ[0] + Â[i][1] ∘ ŝ[1] + Â[i][2] ∘ ŝ[2] + Â[i][3] ∘ ŝ[3]) + ê[i] (mod 3329)
       ```
  2. **Cấp độ 2 — Phép nhân 2 đa thức trong miền NTT (`MultiplyNTTs(f, g)`, ký hiệu ∘):**
     - Bạn có 2 mảng 256 số `f` và `g`. Hãy chia mỗi mảng thành **128 cặp 2 số đứng cạnh nhau**:
       - Cặp `0`: `(f[0], f[1])` và `(g[0], g[1])`
       - Cặp `1`: `(f[2], f[3])` và `(g[2], g[3])`
       - ... đến Cặp `127`: `(f[254], f[255])` và `(g[254], g[255])`.
     - **Quy tắc:** Cặp `0` của `f` chỉ nhân với cặp `0` của `g` (ra cặp `0` của kết quả `h`); cặp `1` chỉ nhân với cặp `1`... hoàn toàn không nhân chéo sang cặp khác.
     - **Cách nhân 1 cặp bất kỳ (Cặp thứ k ∈ {0..127}):**
       - Mọi cặp đều dùng **chung một công thức** (chỉ thay đổi giá trị hằng số γₖ). Coi 2 số trong cặp là nhị thức (a₀ + a₁ X) và (b₀ + b₁ X), nhân tung ra được a₀ b₀ + (a₀ b₁ + a₁ b₀)X + a₁ b₁ X², rồi thay X² = γₖ:
         - **Số đầu của cặp (`h[2k]`):** Là phần hệ số tự do (hứng luôn phần a₁ b₁ X² biến thành a₁ b₁ γₖ):
           ```text
           h[2k] = (a₀ b₀ + a₁ b₁ · γₖ) mod 3329
           ```
         - **Số sau của cặp (`h[2k+1]`):** Là hệ số đi với X:
           ```text
           h[2k+1] = (a₀ b₁ + a₁ b₀) mod 3329
           ```
       - **Cách tra hằng số γₖ (lúc này mới xét cặp chẵn/lẻ):** Vì ở tầng cuối NTT, (X⁴ - z²) tách đôi thành (X² - z) cho **cặp chẵn** và (X² + z) cho **cặp lẻ**, nên cứ 2 cặp liên tiếp dùng chung 1 số trong `zetas[64..127]` nhưng ngược dấu:
         - Cặp 0 (chẵn): γ₀ = +zetas[64] = +17
         - Cặp 1 (lẻ): γ₁ = -zetas[64] = -17 ≡ 3312
         - Cặp 2 (chẵn): γ₂ = +zetas[65], Cặp 3 (lẻ): γ₃ = -zetas[65], ... (tổng quát: γ₂ₘ = +zetas[64+m] và γ₂ₘ₊₁ = -zetas[64+m]).
     - *Ví dụ số cụ thể cho Cặp 0 (chẵn, dùng γ₀ = +17):* `f` có `(f[0], f[1]) = (2, 3)`, `g` có `(g[0], g[1]) = (4, 5)`:
       - `h[0]` = (2 × 4 + 3 × 5 × 17) mod 3329 = 8 + 255 = **263**.
       - `h[1]` = (2 × 5 + 3 × 4) mod 3329 = 10 + 12 = **22**.
     - *Ví dụ số cụ thể cho Cặp 1 (lẻ, dùng γ₁ = -17 ≡ 3312):* Giả sử `f` có `(f[2], f[3]) = (2, 3)`, `g` có `(g[2], g[3]) = (4, 5)`:
       - `h[2]` = (2 × 4 + 3 × 5 × (-17)) mod 3329 = (8 - 255) mod 3329 = -247 mod 3329 = **3082** *(nếu tính bằng 3312: (8 + 15 × 3312) mod 3329 = 49688 mod 3329 = **3082**)*.
       - `h[3]` = (2 × 5 + 3 × 4) mod 3329 = 10 + 12 = **22**.
  3. **Cấp độ 3 — Phép cộng (`+`):**
     - Cộng 2 mảng 256 số hoàn toàn giống cộng mảng bình thường: lấy từng ô cùng vị trí cộng lại rồi mod 3329:
       `ket_qua[0] = (A[0] + B[0]) mod 3329`, ..., `ket_qua[255] = (A[255] + B[255]) mod 3329`.
     - *Ví dụ:* `[100, 3300, ...]` + `[50, 100, ...]` = `[150, 71, ...]` (vì 3300 + 100 = 3400 ≡ 71 (mod 3329)).

#### Bước 7: Đóng gói khóa K-PKE (`ek_PKE`, `dk_PKE`)
- **Tại sao cần làm vậy?**
  - Các hệ số đa thức nằm trong [0, 3328], mỗi hệ số cần 12 bits (2¹² = 4096 > 3329). Đóng gói 12-bit giúp không lãng phí không gian (như lưu kiểu `uint16` 16-bit) và chuẩn hóa thành mảng byte để truyền/lưu trữ.
  - `ek_PKE` chỉ nén t̂ + gắn ρ (32 bytes) để bên kia tái tạo Â.
  - `dk_PKE` chỉ lưu ŝ (không cần lưu ê vì sau này giải mã chỉ cần ŝ).
- **Làm như thế nào?**
  - **Cơ chế `ByteEncode_12` (làm ngược lại thao tác tách byte của `SampleNTT` ở Bước 3):**
    - Mỗi cặp 2 hệ số 12-bit liên tiếp (a, b) (24 bits) được nén vào **3 bytes** (B₀, B₁, B₂) theo thứ tự little-endian:
      - B₀ = a mod 256 (8 bit thấp của a)
      - B₁ = ⌊ a / 256 ⌋ + 16 · (b mod 16) (4 bit cao của a ở nửa thấp + 4 bit thấp của b ở nửa cao)
      - B₂ = ⌊ b / 16 ⌋ (8 bit cao của b)
    - *Ví dụ:* `a = 0x312` (`786`), `b = 0x45F` (`1119`) ⟹ `B0 = 0x12`, `B1 = 0xF3`, `B2 = 0x45`.
  - **Tính kích thước đầu ra (ML-KEM-1024 có k = 4):**
    - 1 đa thức (256 hệ số) → 256 × 12 / 8 = **384 bytes**.
    - 1 vector (4 đa thức) → 4 × 384 = **1536 bytes**.
    - **`ek_PKE`:** `ByteEncode_12(t_hat)` (1536 B) ‖ ρ (32 B) = **1568 bytes**.
    - **`dk_PKE`:** `ByteEncode_12(s_hat)` = **1536 bytes** *(đây chính là đóng gói vector ŝ — tức s **đã qua NTT** ở Bước 5, không phải s gốc; vì ở miền NTT các hệ số trải đều [0, 3328] nên cần 12-bit, và lưu sẵn ŝ giúp `Decaps` không phải chạy `NTT` lại cho s)*.

#### Bước 8: Đóng gói khóa ML-KEM (`ek`, `dk`)
- **Tại sao cần làm vậy?**
  - K-PKE mới chỉ an toàn CPA (chống nghe lén thụ động). Để đạt an toàn **CCA2** (chống kẻ tấn công chủ động gửi ciphertext giả mạo để dò khóa bí mật), ML-KEM bọc K-PKE bằng biến đổi **Fujisaki-Okamoto (FO)**, đòi hỏi `Decaps` phải:
    1. **Tái mã hóa** lại m' để kiểm tra tính hợp lệ của c ⟹ cần lưu sẵn `ek` bên trong `dk`.
    2. **Có sẵn H(ek):** `Decaps` dùng h = `H(ek)` (32 bytes, `SHA3-256(ek)`) lưu trong `dk` làm đầu vào của G(m' ‖ h). Phép kiểm tra hash ở Mục 7.3 vẫn tính lại `H(ek)` để so với h; chỉ bỏ được phép tính lại này khi hệ thống đã bảo đảm `dk` hợp lệ bằng cách khác (SP 800-227).
    3. **Từ chối ngầm (Implicit Rejection):** nếu ciphertext giả mạo, trả về khóa giả K̄ = J(z ‖ c) thay vì báo lỗi ⟹ cần lưu giá trị ngẫu nhiên bí mật z (32 bytes, sinh từ Bước 1 độc lập với d) trong `dk`.
- **Làm như thế nào?**
  - **`ek`** (1568 bytes) ← lấy nguyên `ek_PKE`.
  - **`dk` (3168 bytes) — Con số `3168` từ đâu ra & cách ghép 4 mảnh:**
    - Không có phép tính toán hay nén bit nào thêm — chỉ là **nối đuôi liên tiếp (`concatenation` / `memcpy`)** 4 mảng byte vào một mảng duy nhất `dk[0..3167]`:
      | Thứ tự | Mảnh byte | Vị trí trong `dk` | Kích thước | Nguồn gốc |
      | :---: | :--- | :--- | :---: | :--- |
      | 1 | `dk_PKE` | `dk[0 .. 1535]` | **1536 B** | `ByteEncode_12(s_hat)` (Bước 7) |
      | 2 | `ek` | `dk[1536 .. 3103]` | **1568 B** | `ek_PKE` = `ByteEncode_12(t_hat) \|\| rho` (Bước 7) |
      | 3 | `H(ek)` | `dk[3104 .. 3135]` | **32 B** | `SHA3-256(ek)` |
      | 4 | `z` | `dk[3136 .. 3167]` | **32 B** | Seed ngẫu nhiên 32B sinh ở Bước 1 |
    - **Tổng kích thước:** 1536 + 1568 + 32 + 32 = **3168 bytes** *(theo công thức tổng quát FIPS 203 là 768k + 96 = 768 × 4 + 96 = 3168)*.
    - **Tại sao `ek` dài 1568 bytes vẫn đưa vào `SHA3-256` được?**
      - Các hàm băm (`SHA3-256`, `SHA3-512`) nhận **đầu vào độ dài bất kỳ** (từ 0 byte đến hàng GB) và luôn nén ra đầu ra cố định (`32 B` hoặc `64 B`). Ở Bước 2 chỉ đưa 33 bytes vào `SHA3-512` là do dữ liệu `d || 0x04` tình cờ dài 33 bytes, chứ không phải giới hạn của hàm băm.
      - Cụ thể, `SHA3-256` có block đầu vào `rate = 136 bytes`. Khi băm `ek` (1568 bytes), nó cắt `ek` thành **12 khúc** (11 × 136 + 72 = 1568), lần lượt XOR từng khúc 136 bytes vào State và chạy 24 vòng Keccak (khúc cuối có 72 bytes dữ liệu + padding `0x06..0x80` cho đủ 136 bytes), rồi cuối cùng đọc ra **32 bytes** làm `H(ek)`.
