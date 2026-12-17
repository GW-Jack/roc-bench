#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if defined(__aarch64__)
#include <arm_neon.h>

static inline uint16_t neon_movemask_u8(uint8x16_t m) {
    static const uint8_t weights[16] = {
        1, 2, 4, 8, 16, 32, 64, 128,
        1, 2, 4, 8, 16, 32, 64, 128
    };
    uint8x16_t w = vld1q_u8(weights);
    uint8x16_t masked = vandq_u8(m, w);
    uint8_t lo = vaddv_u8(vget_low_u8(masked));
    uint8_t hi = vaddv_u8(vget_high_u8(masked));
    return (uint16_t)lo | ((uint16_t)hi << 8);
}
#elif defined(__x86_64__) && defined(__SSSE3__)
#include <emmintrin.h>
#include <tmmintrin.h>
#endif

int main(int argc, char **argv) {
    (void)argv;
    uint64_t extra = argc > 1 ? (uint64_t)(argc - 1) : 0;
    if (extra > 23) extra = 23;
    uint64_t n_blocks = 131072ULL + extra * 1024ULL;
    uint64_t n_bytes = n_blocks * 16ULL;

    static const char alphabet[32] = "0123456789abcdef,:\"\n xyz_+-*/=;|";
    static const uint8_t lut_arr[16] = {3, 7, 1, 11, 5, 13, 2, 17, 4, 19, 6, 23, 8, 29, 9, 31};
    static const uint8_t ref_arr[16] = {65, 66, 67, 68, 69, 70, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57};

    uint8_t *buf = (uint8_t *)malloc(n_bytes);
    if (!buf) abort();
    uint64_t rng = 0x9e3779b97f4a7c15ULL;
    for (uint64_t i = 0; i < n_bytes; i++) {
        rng = rng * 6364136223846793005ULL + 1442695040888963407ULL;
        buf[i] = (uint8_t)alphabet[rng >> 59];
    }

    uint64_t commas = 0, newlines = 0, quotes = 0, struct_hash = 0, cls_sum = 0, sad_sum = 0;

#if defined(__aarch64__)
    const uint8x16_t v_comma = vdupq_n_u8(44);
    const uint8x16_t v_nl    = vdupq_n_u8(10);
    const uint8x16_t v_quote = vdupq_n_u8(34);
    const uint8x16_t v_colon = vdupq_n_u8(58);
    const uint8x16_t v_0f    = vdupq_n_u8(0x0F);
    const uint8x16_t v_a     = vdupq_n_u8(97);
    const uint8x16_t v_z     = vdupq_n_u8(122);
    const uint8x16_t v_32    = vdupq_n_u8(32);
    const uint8x16_t v_lut   = vld1q_u8(lut_arr);
    const uint8x16_t v_ref   = vld1q_u8(ref_arr);

    for (uint64_t rep = 0; rep < 6; rep++) {
        for (uint64_t blk = 0; blk < n_blocks; blk++) {
            uint8x16_t v = vld1q_u8(buf + blk * 16ULL);
            uint8x16_t mc   = vceqq_u8(v, v_comma);
            uint8x16_t mn   = vceqq_u8(v, v_nl);
            uint8x16_t mq   = vceqq_u8(v, v_quote);
            uint8x16_t mcol = vceqq_u8(v, v_colon);

            uint16_t bm_c = neon_movemask_u8(mc);
            uint16_t bm_n = neon_movemask_u8(mn);
            uint16_t bm_q = neon_movemask_u8(mq);
            uint16_t bm_s = neon_movemask_u8(vorrq_u8(vorrq_u8(mc, mn), vorrq_u8(mq, mcol)));

            commas   += (uint64_t)__builtin_popcount(bm_c);
            newlines += (uint64_t)__builtin_popcount(bm_n);
            quotes   += (uint64_t)__builtin_popcount(bm_q);
            struct_hash ^= ((uint64_t)bm_s * (blk + 1ULL)) + ((uint64_t)bm_c << 17);

            uint8x16_t cls = vqtbl1q_u8(v_lut, vandq_u8(v, v_0f));
            cls_sum += (uint64_t)vaddlvq_u8(cls);

            uint8x16_t is_lo = vandq_u8(vcgeq_u8(v, v_a), vcleq_u8(v, v_z));
            uint8x16_t up = vbslq_u8(is_lo, vsubq_u8(v, v_32), v);
            sad_sum += (uint64_t)vaddlvq_u8(vabdq_u8(up, v_ref));
        }
    }
#elif defined(__x86_64__) && defined(__SSSE3__)
    const __m128i v_comma = _mm_set1_epi8(44);
    const __m128i v_nl    = _mm_set1_epi8(10);
    const __m128i v_quote = _mm_set1_epi8(34);
    const __m128i v_colon = _mm_set1_epi8(58);
    const __m128i v_0f    = _mm_set1_epi8(0x0F);
    const __m128i v_a_sub = _mm_set1_epi8((char)(97 - 128));
    const __m128i v_z_sub = _mm_set1_epi8((char)(122 - 128));
    const __m128i v_bias  = _mm_set1_epi8((char)-128);
    const __m128i v_32    = _mm_set1_epi8(32);
    const __m128i v_zero  = _mm_setzero_si128();
    const __m128i v_lut   = _mm_loadu_si128((const __m128i *)lut_arr);
    const __m128i v_ref   = _mm_loadu_si128((const __m128i *)ref_arr);

    for (uint64_t rep = 0; rep < 6; rep++) {
        for (uint64_t blk = 0; blk < n_blocks; blk++) {
            __m128i v = _mm_loadu_si128((const __m128i *)(buf + blk * 16ULL));
            __m128i mc   = _mm_cmpeq_epi8(v, v_comma);
            __m128i mn   = _mm_cmpeq_epi8(v, v_nl);
            __m128i mq   = _mm_cmpeq_epi8(v, v_quote);
            __m128i mcol = _mm_cmpeq_epi8(v, v_colon);

            uint16_t bm_c = (uint16_t)_mm_movemask_epi8(mc);
            uint16_t bm_n = (uint16_t)_mm_movemask_epi8(mn);
            uint16_t bm_q = (uint16_t)_mm_movemask_epi8(mq);
            uint16_t bm_s = (uint16_t)_mm_movemask_epi8(_mm_or_si128(_mm_or_si128(mc, mn), _mm_or_si128(mq, mcol)));

            commas   += (uint64_t)__builtin_popcount(bm_c);
            newlines += (uint64_t)__builtin_popcount(bm_n);
            quotes   += (uint64_t)__builtin_popcount(bm_q);
            struct_hash ^= ((uint64_t)bm_s * (blk + 1ULL)) + ((uint64_t)bm_c << 17);

            __m128i cls = _mm_shuffle_epi8(v_lut, _mm_and_si128(v, v_0f));
            __m128i cls_sad = _mm_sad_epu8(cls, v_zero);
            cls_sum += (uint64_t)_mm_cvtsi128_si64(cls_sad) + (uint64_t)_mm_cvtsi128_si64(_mm_srli_si128(cls_sad, 8));

            __m128i vb = _mm_add_epi8(v, v_bias);
            __m128i ge_a = _mm_or_si128(_mm_cmpgt_epi8(vb, v_a_sub), _mm_cmpeq_epi8(vb, v_a_sub));
            __m128i le_z = _mm_or_si128(_mm_cmplt_epi8(vb, v_z_sub), _mm_cmpeq_epi8(vb, v_z_sub));
            __m128i is_lo = _mm_and_si128(ge_a, le_z);
            __m128i up = _mm_sub_epi8(v, _mm_and_si128(is_lo, v_32));
            __m128i sad = _mm_sad_epu8(up, v_ref);
            sad_sum += (uint64_t)_mm_cvtsi128_si64(sad) + (uint64_t)_mm_cvtsi128_si64(_mm_srli_si128(sad, 8));
        }
    }
#else
    for (uint64_t rep = 0; rep < 6; rep++) {
        for (uint64_t blk = 0; blk < n_blocks; blk++) {
            const uint8_t *p = buf + blk * 16ULL;
            uint16_t bm_c = 0, bm_n = 0, bm_q = 0, bm_s = 0;
            uint32_t csum = 0, ssum = 0;
            for (int k = 0; k < 16; k++) {
                uint8_t b = p[k];
                uint16_t bit = (uint16_t)(1u << k);
                if (b == 44) { bm_c |= bit; bm_s |= bit; }
                else if (b == 10) { bm_n |= bit; bm_s |= bit; }
                else if (b == 34) { bm_q |= bit; bm_s |= bit; }
                else if (b == 58) { bm_s |= bit; }
                csum += lut_arr[b & 0x0Fu];
                uint8_t up = (b >= 97 && b <= 122) ? (uint8_t)(b - 32) : b;
                int d = (int)up - (int)ref_arr[k];
                ssum += (uint32_t)(d < 0 ? -d : d);
            }
            commas += (uint64_t)__builtin_popcount(bm_c);
            newlines += (uint64_t)__builtin_popcount(bm_n);
            quotes += (uint64_t)__builtin_popcount(bm_q);
            struct_hash ^= ((uint64_t)bm_s * (blk + 1ULL)) + ((uint64_t)bm_c << 17);
            cls_sum += csum;
            sad_sum += ssum;
        }
    }
#endif

    printf("simd_csv_scan=%llu:%llu:%llu:%llu:%llu:%llu\n",
           (unsigned long long)commas, (unsigned long long)newlines,
           (unsigned long long)quotes, (unsigned long long)struct_hash,
           (unsigned long long)cls_sum, (unsigned long long)sad_sum);
    free(buf);
    return 0;
}
