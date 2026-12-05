# ML-KEM-1024 (FIPS 203) — Phần 3: `Decaps` (Mở gói khóa)

> **Tài liệu này thuộc bộ 3 file học ML-KEM-1024:**  
> [01 - KeyGen](ML-KEM-1024_01_KeyGen.md) | [02 - Encaps](ML-KEM-1024_02_Encaps.md) | [03 - Decaps](ML-KEM-1024_03_Decaps.md)  
> *Nguồn đối chiếu: FIPS 203 — Algorithm 15 (`K-PKE.Decrypt`), Algorithm 18 (`ML-KEM.Decaps_internal`), Algorithm 21 (`ML-KEM.Decaps`), Mục 7.3 (kiểm tra `dk` và `c`).*

---

## Tổng quan ML-KEM-1024 (FIPS 203)

### 0.1. Tham số cố định (FIPS 203 - ML-KEM-1024)
| Tham số | Giá trị | Ý nghĩa |
| :--- | :---: | :--- |
| n | 256 | Bậc đa thức trong vành R_q = ℤ_q[X]/(X²⁵⁶+1) |
| q | 3329 | Modulo số nguyên tố (q = 2⁸ · 13 + 1) |
| k | 4 | Kích thước ma trận A ∈ R_q⁴ˣ⁴ và vector s, e, t ∈ R_q⁴ |
| η₁, η₂ | 2, 2 | Tham số phân phối nhị thức tâm (`CBD`) cho nhiễu |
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

## Phần 3: `Decaps` (Mở gói lấy lại shared key `K` từ `dk` và `c`)

> **Đầu vào:** Khóa bí mật `dk` (3168 bytes), ciphertext `c` (1568 bytes)  
> **Đầu ra:** Shared key `K` (32 bytes) — *luôn trả về 32 byte, kể cả khi `c` bị giả mạo (implicit rejection)*

### Hai tầng hàm
| Hàm | Vai trò | Có dùng ngẫu nhiên? |
| :--- | :--- | :---: |
| `ML-KEM.Decaps(dk, c)` (Alg. 21) | Kiểm tra đầu vào rồi gọi hàm nội bộ | Không |
| `ML-KEM.Decaps_internal(dk, c)` (Alg. 18) | Giải mã, tái mã hóa, so sánh, chọn khóa | Không |

### Bố cục `dk` (tạo từ KeyGen Bước 8)
| Mảnh | Vị trí trong `dk` | Kích thước | Công thức tổng quát |
| :--- | :--- | :---: | :--- |
| `dk_PKE` (ŝ) | `dk[0 : 1536]` | 1536 B | `dk[0 : 384k]` |
| `ek_PKE` (= `ek`) | `dk[1536 : 3104]` | 1568 B | `dk[384k : 768k+32]` |
| `h` = `H(ek)` | `dk[3104 : 3136]` | 32 B | `dk[768k+32 : 768k+64]` |
| `z` | `dk[3136 : 3168]` | 32 B | `dk[768k+64 : 768k+96]` |

### Các hành động nhỏ bên trong `ML-KEM.Decaps`:
1. **Kiểm tra đầu vào (Mục 7.3):**
   - *Ciphertext type check:* `c` dài đúng 32(dᵤ k + dᵥ) = 1568 bytes. **Bắt buộc ở mỗi lần `Decaps`.**
   - *Decapsulation key type check:* `dk` dài đúng 768k + 96 = 3168 bytes.
   - *Hash check:* H(dk[1536:3104]) ≟ dk[3104:3136]; sai thì từ chối. *(Hai kiểm tra liên quan tới `dk` không cần lặp ở mọi lần chạy nếu đã có đảm bảo từ nơi khác theo SP 800-227.)*
2. **Tách các thành phần của `dk`:** `dk_PKE`, `ek_PKE`, `h`, `z` như bảng trên.
3. **Giải mã tìm lại m' bằng `K-PKE.Decrypt(dk_PKE, c)` (Alg. 15):**
   - **3.1. Tách & giải nén ciphertext:**
     - c₁ ← c[0:1408], c₂ ← c[1408:1568].
     - u' ← Decompress₁₁(ByteDecode₁₁(c₁)) (chạy 4 lần, mỗi lần 352 bytes).
     - v' ← Decompress₅(ByteDecode₅(c₂)).
   - **3.2. Giải nén khóa bí mật:** ŝ ← ByteDecode₁₂(dk_PKE).
   - **3.3. Tính đa thức chứa thông điệp:**
     ```text
     w ← v' - NTT⁻¹(ŝᵀ ∘ NTT(u'))
     ```
     (4 lần `NTT` cho u', 1 lần `NTT^-1`).
   - **3.4. Khôi phục bit:** m' ← ByteEncode₁(Compress₁(w)) — hệ số gần 0 → bit 0, gần ⌈ q/2 ⌋ = 1665 → bit 1.
4. **Dẫn xuất khóa ứng viên và seed tái mã hóa:** (K', r') ← G(m' ‖ h).
5. **Tính khóa từ chối ngầm:** K̄ ← J(z ‖ c) (`SHAKE256`, 32 bytes).
6. **Tái mã hóa:** c' ← K-PKE.Encrypt(ek_PKE, m', r') — cùng thuật toán như `Encaps` Bước 4 (xem file 02).
7. **So sánh và chọn khóa:**
   - Nếu c ≠ c' thì K' ← K̄.
   - Trả về K'.
   - Cờ so sánh c ≟ c' là dữ liệu bí mật: phải **hủy trước khi kết thúc** và **không được trả ra ngoài dưới bất kỳ dạng nào**. Khi triển khai, phép so sánh và chọn khóa nên chạy hằng thời gian.

### Vì sao giải mã đúng (tại sao m' = m)
Từ u = Aᵀ y + e₁ và v = tᵀ y + e₂ + μ với t = As + e:
```text
w = v - sᵀ u = μ + (eᵀ y - sᵀ e₁ + e₂) [nhiễu nhỏ] + (sai số nén (dᵤ, dᵥ)) [nhỏ]
```
Phần nhiễu cộng sai số nén nhỏ hơn ≈ q/4 nên `Compress_1` khôi phục đúng từng bit của m. Xác suất sai (decryption failure) của ML-KEM-1024 là ≈ 2^(-174.8).

### Cơ chế FO và từ chối ngầm (Implicit Rejection)
- **Tái mã hóa & so sánh:** `Decaps` mã hóa lại m' bằng đúng seed r' mà `Encaps` lẽ ra đã dùng. Ciphertext hợp lệ khi và chỉ khi c' = c.
- **Nếu c ≠ c':** không báo lỗi mà trả về K̄ = J(z ‖ c) — một khóa trông ngẫu nhiên, phụ thuộc vào z bí mật, nên kẻ tấn công không phân biệt được "giải mã thành công" hay "bị từ chối", và không dò được thông tin về s.
- **Vì sao K' gắn với h = H(ek):** khóa chung K phụ thuộc cả m và ek, giúp ràng buộc khóa với đúng khóa công khai.

### Tóm tắt luồng dữ liệu
```text
c ─► c1 ─► Decompress11 ─► u' ─► NTT ─┐
  └► c2 ─► Decompress5  ─► v' ────────┼─► w = v' − NTT⁻¹(ŝᵀ∘NTT(u')) ─► Compress1 ─► m'
dk_PKE ─► ŝ ──────────────────────────┘
m' , h ─► G(m' ‖ h) ─► K' , r'
ek_PKE , m' , r' ─► K-PKE.Encrypt ─► c'
z , c ─► J(z ‖ c) ─► K̄
c' == c ?  ── có ─► trả K'
           └─ không ─► trả K̄
```
