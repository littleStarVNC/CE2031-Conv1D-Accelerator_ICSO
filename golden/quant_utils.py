"""
quant_utils.py — Hàm thuần numpy cho INT8 post-training quantization,
KHÔNG phụ thuộc torch, để unit test được trong sandbox trước khi ghép vào
quantize.py (torch-dependent, không chạy được trong sandbox này).

Scheme: per-channel symmetric cho weight, per-tensor symmetric cho
activation (chuẩn TFLite/TensorRT INT8), bias/accumulator INT32.
"""
import numpy as np


# ---------------------------------------------------------------------------
# BatchNorm folding — CÔNG THỨC QUAN TRỌNG NHẤT, dễ sai nhất, cần test kỹ
# ---------------------------------------------------------------------------
def fold_batchnorm_into_conv(conv_weight, conv_bias, bn_gamma, bn_beta,
                              bn_running_mean, bn_running_var, eps=1e-5):
    """
    Gộp BatchNorm1d (sau Conv1d, chạy ở eval mode) vào chính Conv1d.

    BatchNorm eval mode: y = gamma * (x - running_mean) / sqrt(running_var + eps) + beta
    Conv1d: x = W * input + b   (W shape: (out_ch, in_ch, kernel))

    => y = gamma/sqrt(var+eps) * W * input + [gamma/sqrt(var+eps)*(b - mean) + beta]

    Trả về (new_weight, new_bias) sao cho Conv1d(new_weight, new_bias) tương
    đương chính xác Conv1d(W,b) rồi BatchNorm1d, ở eval mode.

    conv_weight: (out_ch, in_ch, kernel) — numpy array
    conv_bias:   (out_ch,) — numpy array (có thể là None -> coi như 0)
    bn_*:        (out_ch,) — numpy array
    """
    if conv_bias is None:
        conv_bias = np.zeros(conv_weight.shape[0], dtype=conv_weight.dtype)

    std = np.sqrt(bn_running_var + eps)
    scale = bn_gamma / std  # (out_ch,)

    new_weight = conv_weight * scale[:, None, None]
    new_bias = scale * (conv_bias - bn_running_mean) + bn_beta

    return new_weight, new_bias


# ---------------------------------------------------------------------------
# Weight quantization — per-channel symmetric, INT8 range [-127, 127]
# ---------------------------------------------------------------------------
def compute_per_channel_weight_scale(weight, channel_axis=0):
    """
    weight: (out_ch, ...) numpy array.
    Trả về scale (out_ch,): scale[c] = max(abs(weight[c])) / 127.
    Nếu 1 channel toàn số 0 -> scale=1e-8 (tránh chia 0, không dùng 0 vì sẽ
    gây lỗi dequantize, giá trị này khiến quantized weight cũng =0, đúng ý
    nghĩa vật lý "channel chết").
    """
    out_ch = weight.shape[channel_axis]
    scales = np.zeros(out_ch, dtype=np.float64)
    for c in range(out_ch):
        w_c = np.take(weight, c, axis=channel_axis)
        max_abs = np.max(np.abs(w_c))
        scales[c] = max_abs / 127.0 if max_abs > 0 else 1e-8
    return scales


def quantize_per_channel(weight, scales, channel_axis=0):
    """Trả về (int8 array cùng shape weight, đã clip [-127,127])."""
    scales_bc_shape = [1] * weight.ndim
    scales_bc_shape[channel_axis] = -1
    scales_bc = scales.reshape(scales_bc_shape)
    q = np.round(weight / scales_bc)
    q = np.clip(q, -127, 127)
    return q.astype(np.int8)


def dequantize_per_channel(q_weight, scales, channel_axis=0):
    scales_bc_shape = [1] * q_weight.ndim
    scales_bc_shape[channel_axis] = -1
    scales_bc = scales.reshape(scales_bc_shape)
    return q_weight.astype(np.float64) * scales_bc


# ---------------------------------------------------------------------------
# Activation quantization — per-tensor symmetric, calibrate bằng percentile
# (không dùng max tuyệt đối để tránh 1 outlier hiếm làm scale bị kéo giãn)
# ---------------------------------------------------------------------------
def compute_activation_scale(calib_values, percentile=99.9):
    """
    calib_values: 1D hoặc ND numpy array (toàn bộ giá trị activation thu
    thập được từ tập calibration, đã flatten).
    Trả về scale (float): dựa trên percentile của |x|, chia 127.
    """
    flat = np.abs(np.asarray(calib_values).flatten())
    if flat.size == 0:
        raise ValueError("calib_values rỗng, không tính được activation scale")
    clip_val = np.percentile(flat, percentile)
    if clip_val <= 0:
        raise ValueError("percentile value <= 0, dữ liệu calibration suy biến")
    return clip_val / 127.0


def quantize_per_tensor(x, scale):
    q = np.round(np.asarray(x) / scale)
    q = np.clip(q, -127, 127)
    return q.astype(np.int8)


def dequantize_per_tensor(q, scale):
    return q.astype(np.float64) * scale


# ---------------------------------------------------------------------------
# Bias quantization (INT32, scale = weight_scale * input_activation_scale)
# ---------------------------------------------------------------------------
def quantize_bias(bias, weight_scales_per_channel, input_activation_scale):
    """
    bias: (out_ch,)
    weight_scales_per_channel: (out_ch,)
    input_activation_scale: scalar (scale của activation ĐẦU VÀO layer này)
    Trả về int32 array (out_ch,).
    """
    bias_scale = weight_scales_per_channel * input_activation_scale
    q = np.round(bias / bias_scale)
    # INT32 range rất rộng, không cần clip trong thực tế với model nhỏ này,
    # nhưng vẫn clip để an toàn tuyệt đối, tránh overflow khi export.
    q = np.clip(q, -2_147_483_648, 2_147_483_647)
    return q.astype(np.int64)  # dùng int64 python-side để chứa an toàn, RTL sẽ là 32-bit


# ---------------------------------------------------------------------------
# Fixed-point requantization multiplier: M = s_in * s_w / s_out
# Biểu diễn M ≈ M0 / 2^shift với M0 là int32 (chuẩn kỹ thuật TFLite/gemmlowp
# "QuantizeMultiplier"), để RTL chỉ cần 1 phép nhân số nguyên + dịch bit,
# không cần chia/số thực.
# ---------------------------------------------------------------------------
def compute_requant_multiplier(M, mantissa_bits=31):
    """
    M: float, thường nằm trong (0, 1) sau khi requantize giữa 2 layer INT8.
    Trả về (M0: int32, shift: int) sao cho M ≈ M0 / 2^shift,
    với M0 nằm trong [2^(mantissa_bits-1), 2^mantissa_bits) (chuẩn hoá về
    dạng "normalized fixed-point mantissa").
    """
    if M <= 0:
        raise ValueError(f"M phải > 0, hiện tại {M}")

    shift = 0
    m = M
    # Đưa m về khoảng [0.5, 1) trước, theo đúng kỹ thuật frexp
    mantissa, exponent = np.frexp(m)  # m = mantissa * 2^exponent, mantissa in [0.5,1)
    # BUG ĐÃ SỬA (phát hiện qua unit test): np.frexp trả về exponent kiểu
    # numpy.int32, nếu không ép kiểu int() Python thuần ngay tại đây, biến
    # `shift` bị nhiễm dtype numpy.int32 -> phép `2 ** shift` ở nơi khác
    # dùng số học int32 giới hạn (tràn số/wrap âm) thay vì số nguyên Python
    # không giới hạn độ lớn. Ép kiểu ngay từ đây để toàn bộ pipeline phía
    # sau chỉ làm việc với python int thuần.
    exponent = int(exponent)
    shift = int(mantissa_bits - exponent)
    M0 = int(round(float(mantissa) * (1 << mantissa_bits)))

    # Xử lý biên: round có thể đẩy M0 = 2^mantissa_bits (tràn 1 bit)
    if M0 == (1 << mantissa_bits):
        M0 //= 2
        shift -= 1

    return M0, shift


def apply_requant_multiplier(acc_int32, M0, shift):
    """
    Mô phỏng phép nhân+dịch bit RTL sẽ làm: round(acc * M0 / 2^shift).

    LƯU Ý QUAN TRỌNG (bug đã tìm và sửa qua unit test): `shift` lấy từ
    compute_requant_multiplier() đã tự đủ để tái tạo M0/2^shift = M (đã
    verify riêng ở test đó). Hàm này KHÔNG được cộng thêm mantissa_bits lần
    nữa — bản gốc từng làm total_shift=shift+mantissa_bits, gây double-count,
    khiến rounding term (1<<66) lấn át hoàn toàn signal thật, kết quả luôn
    ra 0. Phát hiện được nhờ unit test so kết quả int với kỳ vọng float.

    Trả về giá trị int (round-to-nearest), KHÔNG mô phỏng tràn thanh ghi cụ
    thể của RTL — đó là việc verify riêng khi viết RTL testbench thật.
    """
    acc_int32 = int(acc_int32)
    M0 = int(M0)
    shift = int(shift)

    product = acc_int32 * M0
    if shift > 0:
        rounding = 1 << (shift - 1)
        result = (product + rounding) >> shift
    else:
        result = product << (-shift)
    return result


# ---------------------------------------------------------------------------
# INT8 Conv1D forward simulation — mô phỏng bằng số nguyên (numpy int64 nội
# bộ để tránh tràn số khi mô phỏng, RTL thật sẽ dùng INT32 accumulator cụ
# thể — verify riêng ở RTL testbench). Dùng để kiểm tra quantization có làm
# hỏng độ chính xác nhiều không, TRƯỚC KHI đụng RTL.
# ---------------------------------------------------------------------------
 
def int8_conv1d_forward(x_int8, weight_int8, bias_int32, stride, padding,
                          requant_M0_per_channel, requant_shift_per_channel,
                          apply_relu=True):
    in_ch, L = x_int8.shape
    out_ch, _, K = weight_int8.shape
 
    x_pad = np.pad(x_int8.astype(np.int64), ((0, 0), (padding, padding)))
    L_pad = x_pad.shape[1]
    out_len = (L_pad - K) // stride + 1
 
    acc = np.zeros((out_ch, out_len), dtype=np.int64)
    w64 = weight_int8.astype(np.int64)
 
    for oc in range(out_ch):
        for t in range(out_len):
            start = t * stride
            patch = x_pad[:, start:start + K]
            acc[oc, t] = np.sum(patch * w64[oc]) + int(bias_int32[oc])
 
    if apply_relu:
        acc = np.maximum(acc, 0)
 
    out_int8 = np.zeros((out_ch, out_len), dtype=np.int64)
    for oc in range(out_ch):
        M0_c = int(requant_M0_per_channel[oc])
        shift_c = int(requant_shift_per_channel[oc])
        for t in range(out_len):
            out_int8[oc, t] = apply_requant_multiplier(acc[oc, t], M0_c, shift_c)
 
    out_int8 = np.clip(out_int8, -127, 127)
    return out_int8.astype(np.int8)
 
 
def int8_linear_forward(x_int8, weight_int8, bias_int32,
                          requant_M0_per_channel=None, requant_shift_per_channel=None,
                          apply_relu=False):
    x64 = x_int8.astype(np.int64)
    w64 = weight_int8.astype(np.int64)
    out_features = weight_int8.shape[0]
 
    acc = np.zeros((out_features,), dtype=np.int64)
    for oc in range(out_features):
        acc[oc] = np.sum(x64 * w64[oc]) + int(bias_int32[oc])
 
    if apply_relu:
        acc = np.maximum(acc, 0)
 
    if requant_M0_per_channel is None:
        return acc
 
    out_int8 = np.zeros((out_features,), dtype=np.int64)
    for oc in range(out_features):
        M0_c = int(requant_M0_per_channel[oc])
        shift_c = int(requant_shift_per_channel[oc])
        out_int8[oc] = apply_requant_multiplier(acc[oc], M0_c, shift_c)
 
    out_int8 = np.clip(out_int8, -127, 127)
    return out_int8.astype(np.int8)


# ---------------------------------------------------------------------------
# BATCHED (vectorized) versions — dùng cho verify_int8.py chạy trên toàn bộ
# val set (8060 sample). Bản gốc int8_conv1d_forward/int8_linear_forward ở
# trên dùng vòng lặp Python từng sample/từng output channel - ĐÚNG nhưng CHẬM
# (không khả thi cho hàng nghìn sample). Bản batched dưới đây làm CÙNG PHÉP
# TOÁN SỐ NGUYÊN HỆT bản gốc (không có sai số làm tròn khác nhau, vì mọi
# bước đều là số nguyên) - PHẢI khớp TUYỆT ĐỐI với bản gốc, verify bằng
# cross-check trực tiếp trong test_quant_utils.py (không chỉ "gần đúng").
# ---------------------------------------------------------------------------
def int8_conv1d_forward_batched(x_int8_batch, weight_int8, bias_int32, stride, padding,
                                  requant_M0_per_channel, requant_shift_per_channel,
                                  apply_relu=True):
    """
    x_int8_batch: (B, in_ch, L). Trả về (B, out_ch, out_len) int8, PHẢI khớp
    tuyệt đối với việc gọi int8_conv1d_forward() cho từng sample riêng lẻ.
    """
    B, in_ch, L = x_int8_batch.shape
    out_ch, _, K = weight_int8.shape

    x_pad = np.pad(x_int8_batch.astype(np.int64), ((0, 0), (0, 0), (padding, padding)))
    L_pad = x_pad.shape[2]
    out_len = (L_pad - K) // stride + 1
    w64 = weight_int8.astype(np.int64)

    # Cửa sổ trượt: (B, in_ch, n_windows_full, K), sau đó lấy đúng vị trí
    # theo stride bằng slicing - CÙNG kết quả với vòng lặp `for t in range`
    # `start=t*stride` của bản gốc.
    windows = np.lib.stride_tricks.sliding_window_view(x_pad, K, axis=2)  # (B,in_ch,L_pad-K+1,K)
    windows = windows[:, :, ::stride, :][:, :, :out_len, :]  # (B,in_ch,out_len,K)

    acc = np.einsum("bilk,oik->bol", windows, w64)  # (B, out_ch, out_len)
    acc = acc + bias_int32.astype(np.int64)[None, :, None]

    if apply_relu:
        acc = np.maximum(acc, 0)

    out_int8 = np.zeros_like(acc)
    for oc in range(out_ch):
        M0_c = int(requant_M0_per_channel[oc])
        shift_c = int(requant_shift_per_channel[oc])
        prod = acc[:, oc, :] * M0_c
        if shift_c > 0:
            rounding = 1 << (shift_c - 1)
            out_int8[:, oc, :] = (prod + rounding) >> shift_c
        else:
            out_int8[:, oc, :] = prod << (-shift_c)

    out_int8 = np.clip(out_int8, -127, 127)
    return out_int8.astype(np.int8)


def int8_linear_forward_batched(x_int8_batch, weight_int8, bias_int32,
                                  requant_M0_per_channel=None, requant_shift_per_channel=None,
                                  apply_relu=False):
    """x_int8_batch: (B, in_features). Trả về (B, out_features) - int8 nếu có
    requant, hoặc int64 accumulator thô nếu requant_M0_per_channel=None (dùng
    cho FC2 - lớp logit cuối, không requantize, xem quantize.py)."""
    x64 = x_int8_batch.astype(np.int64)
    w64 = weight_int8.astype(np.int64)

    acc = x64 @ w64.T + bias_int32.astype(np.int64)[None, :]  # (B, out_features)

    if apply_relu:
        acc = np.maximum(acc, 0)

    if requant_M0_per_channel is None:
        return acc

    out_features = weight_int8.shape[0]
    out_int8 = np.zeros_like(acc)
    for oc in range(out_features):
        M0_c = int(requant_M0_per_channel[oc])
        shift_c = int(requant_shift_per_channel[oc])
        prod = acc[:, oc] * M0_c
        if shift_c > 0:
            rounding = 1 << (shift_c - 1)
            out_int8[:, oc] = (prod + rounding) >> shift_c
        else:
            out_int8[:, oc] = prod << (-shift_c)

    out_int8 = np.clip(out_int8, -127, 127)
    return out_int8.astype(np.int8)