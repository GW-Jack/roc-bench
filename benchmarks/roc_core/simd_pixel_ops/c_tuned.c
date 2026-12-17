#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(__aarch64__)
#include <arm_neon.h>
#elif defined(__x86_64__)
#include <emmintrin.h>
#endif

typedef uint32_t u32x4 __attribute__((vector_size(16)));
typedef uint64_t u64x2 __attribute__((vector_size(16)));

static uint8_t *gen_frame(uint64_t n_bytes, uint64_t seed) {
    uint8_t *buf = (uint8_t *)malloc(n_bytes);
    if (!buf) abort();
    uint64_t rng = seed;
    for (uint64_t i = 0; i < n_bytes; i++) {
        rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
        buf[i] = (uint8_t)(rng >> 56);
    }
    return buf;
}

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    uint64_t n_blocks = 16384ULL;
    uint64_t n_bytes = n_blocks * 16ULL;
    uint64_t reps = 80ULL + extra * 2ULL;

    uint8_t * restrict frame_a = gen_frame(n_bytes, 0x123456789abcdef0ULL ^ extra);
    uint8_t * restrict frame_b = gen_frame(n_bytes, 0xfedcba9876543211ULL + extra);
    uint8_t * restrict out = (uint8_t *)calloc(n_bytes, 1);
    if (!out) abort();

    static const int16_t w16_arr[8] = {3, -1, 5, -2, 3, -1, 5, -2};
    const u32x4 v_mul32 = {0x9e3779b1u, 0x85ebca77u, 0xc2b2ae3du, 0x27d4eb2fu};
    const u64x2 v_add64 = {0x9e3779b97f4a7c15ULL, 0xbf58476d1ce4e5b9ULL};

    uint64_t sad_total = 0;
    int64_t dot_total = 0;
    u32x4 h32 = {0x13579bdfu, 0x13579bdfu, 0x13579bdfu, 0x13579bdfu};
    u64x2 h64 = {0x2468ace013579bdfULL, 0x2468ace013579bdfULL};

#if defined(__aarch64__)
    const int16x8_t v_w16 = vld1q_s16(w16_arr);
    const uint16x8_t v_3 = vdupq_n_u16(3);
    for (uint64_t r = 0; r < reps; r++) {
        for (uint64_t blk = 0; blk < n_blocks; blk++) {
            uint64_t off = blk * 16ULL;
            uint8x16_t a = vld1q_u8(frame_a + off);
            uint8x16_t b = vld1q_u8(frame_b + off);

            sad_total += (uint64_t)vaddlvq_u8(vabdq_u8(a, b));

            uint8x16_t avg = vrhaddq_u8(a, b);
            uint16x8_t a_lo = vmovl_u8(vget_low_u8(a));
            uint16x8_t a_hi = vmovl_high_u8(a);
            uint16x8_t b_lo = vmovl_u8(vget_low_u8(b));
            uint16x8_t b_hi = vmovl_high_u8(b);
            uint16x8_t avg_lo = vmovl_u8(vget_low_u8(avg));
            uint16x8_t avg_hi = vmovl_high_u8(avg);

            uint16x8_t out_lo = vshrq_n_u16(vqsubq_u16(vqaddq_u16(vmulq_u16(a_lo, v_3), b_lo), avg_lo), 2);
            uint16x8_t out_hi = vshrq_n_u16(vqsubq_u16(vqaddq_u16(vmulq_u16(a_hi, v_3), b_hi), avg_hi), 2);
            uint8x16_t packed = vcombine_u8(vqmovn_u16(out_lo), vqmovn_u16(out_hi));
            vst1q_u8(out + off, packed);

            int16x8_t i_lo = vreinterpretq_s16_u16(out_lo);
            int32x4_t p_lo = vmull_s16(vget_low_s16(i_lo), vget_low_s16(v_w16));
            int32x4_t p_hi = vmull_high_s16(i_lo, v_w16);
            dot_total += (int64_t)vaddvq_s32(vaddq_s32(p_lo, p_hi));

            u32x4 u32v;
            memcpy(&u32v, &packed, 16);
            h32 = ((h32 ^ u32v) * v_mul32) + (u32v >> 11);
            u64x2 u64v;
            memcpy(&u64v, &h32, 16);
            h64 = ((h64 + u64v) ^ (u64v >> 19)) + v_add64;
        }
    }
    uint64_t out_sum = 0;
    for (uint64_t blk = 0; blk < n_blocks; blk++) {
        out_sum += (uint64_t)vaddlvq_u8(vld1q_u8(out + blk * 16ULL));
    }
#elif defined(__x86_64__)
    const __m128i v_zero = _mm_setzero_si128();
    const __m128i v_w16 = _mm_loadu_si128((const __m128i *)w16_arr);
    for (uint64_t r = 0; r < reps; r++) {
        for (uint64_t blk = 0; blk < n_blocks; blk++) {
            uint64_t off = blk * 16ULL;
            __m128i a = _mm_loadu_si128((const __m128i *)(frame_a + off));
            __m128i b = _mm_loadu_si128((const __m128i *)(frame_b + off));

            __m128i sad = _mm_sad_epu8(a, b);
            sad_total += (uint64_t)_mm_cvtsi128_si64(sad) + (uint64_t)_mm_cvtsi128_si64(_mm_srli_si128(sad, 8));

            __m128i avg = _mm_avg_epu8(a, b);
            __m128i a_lo = _mm_unpacklo_epi8(a, v_zero);
            __m128i a_hi = _mm_unpackhi_epi8(a, v_zero);
            __m128i b_lo = _mm_unpacklo_epi8(b, v_zero);
            __m128i b_hi = _mm_unpackhi_epi8(b, v_zero);
            __m128i avg_lo = _mm_unpacklo_epi8(avg, v_zero);
            __m128i avg_hi = _mm_unpackhi_epi8(avg, v_zero);

            __m128i a3_lo = _mm_add_epi16(a_lo, _mm_slli_epi16(a_lo, 1));
            __m128i a3_hi = _mm_add_epi16(a_hi, _mm_slli_epi16(a_hi, 1));
            __m128i out_lo = _mm_srli_epi16(_mm_subs_epu16(_mm_adds_epu16(a3_lo, b_lo), avg_lo), 2);
            __m128i out_hi = _mm_srli_epi16(_mm_subs_epu16(_mm_adds_epu16(a3_hi, b_hi), avg_hi), 2);
            __m128i packed = _mm_packus_epi16(out_lo, out_hi);
            _mm_storeu_si128((__m128i *)(out + off), packed);

            __m128i dots = _mm_madd_epi16(out_lo, v_w16);
            int32_t dp_arr[4];
            _mm_storeu_si128((__m128i *)dp_arr, dots);
            dot_total += (int64_t)dp_arr[0] + dp_arr[1] + dp_arr[2] + dp_arr[3];

            u32x4 u32v;
            memcpy(&u32v, &packed, 16);
            h32 = ((h32 ^ u32v) * v_mul32) + (u32v >> 11);
            u64x2 u64v;
            memcpy(&u64v, &h32, 16);
            h64 = ((h64 + u64v) ^ (u64v >> 19)) + v_add64;
        }
    }
    uint64_t out_sum = 0;
    for (uint64_t blk = 0; blk < n_blocks; blk++) {
        __m128i s = _mm_sad_epu8(_mm_loadu_si128((const __m128i *)(out + blk * 16ULL)), v_zero);
        out_sum += (uint64_t)_mm_cvtsi128_si64(s) + (uint64_t)_mm_cvtsi128_si64(_mm_srli_si128(s, 8));
    }
#else
    for (uint64_t r = 0; r < reps; r++) {
        for (uint64_t blk = 0; blk < n_blocks; blk++) {
            const uint8_t * restrict pa = frame_a + blk * 16ULL;
            const uint8_t * restrict pb = frame_b + blk * 16ULL;
            uint8_t * restrict po = out + blk * 16ULL;
            uint32_t sad_blk = 0;
            uint16_t lo[8];
            uint8_t packed[16];
            for (int k = 0; k < 16; k++) {
                uint32_t a = pa[k], b = pb[k];
                sad_blk += a > b ? (a - b) : (b - a);
                uint32_t avg = (a + b + 1u) >> 1;
                uint32_t s = a * 3u + b;
                uint32_t v = (s > avg ? (s - avg) : 0u) >> 2;
                if (k < 8) lo[k] = (uint16_t)v;
                uint8_t pv = v > 255u ? 255u : (uint8_t)v;
                packed[k] = pv;
                po[k] = pv;
            }
            sad_total += sad_blk;
            int32_t dp = 0;
            for (int j = 0; j < 8; j++) dp += (int32_t)lo[j] * (int32_t)w16_arr[j];
            dot_total += dp;

            u32x4 u32v;
            memcpy(&u32v, packed, 16);
            h32 = ((h32 ^ u32v) * v_mul32) + (u32v >> 11);
            u64x2 u64v;
            memcpy(&u64v, &h32, 16);
            h64 = ((h64 + u64v) ^ (u64v >> 19)) + v_add64;
        }
    }
    uint64_t out_sum = 0;
    for (uint64_t i = 0; i < n_bytes; i++) out_sum += out[i];
#endif

    uint64_t sum32 = (uint64_t)h32[0] + h32[1] + h32[2] + h32[3];
    uint64_t digest = (h64[0] + h64[1]) ^ sum32;
    printf("simd_pixel_ops=%llu:%lld:%llu:%llu\n",
           (unsigned long long)sad_total, (long long)dot_total,
           (unsigned long long)out_sum, (unsigned long long)digest);
    free(frame_a);
    free(frame_b);
    free(out);
    return 0;
}
