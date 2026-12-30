// Float values travel through the word ABI without allocating or aliasing.
// Finite values have a unique representation, including zero. Structural
// equality can therefore compare their bits inside records and collections.
#include <float.h>
#include <math.h>

_Static_assert(sizeof(double) == sizeof(Word) && FLT_RADIX == 2 &&
               DBL_MANT_DIG == 53 && DBL_MAX_EXP == 1024 && DBL_MIN_EXP == -1021,
               "Blast float requires binary64");

static inline double unpack_float(Word word) {
  double value;

  memcpy(&value, &word, sizeof(value));
  return value;
}

static inline Word pack_float(double value) {
  Word word;

  if (value == 0.0) return 0;
  memcpy(&word, &value, sizeof(word));
  return word;
}

static inline Word finite_float(SITE, double value) {
  if (isnan(value)) FAIL(33);
  if (!isfinite(value)) FAIL(2);
  return pack_float(value);
}

Word rt_floatBits(SITE, Word x) { return x; }

Word rt_floatFromBits(SITE, Word bits) {
  double value = unpack_float(bits);

  if (!isfinite(value)) FAIL(31);
  return pack_float(value);
}

Word bl_float32(SITE, Word input) {
  _Static_assert(sizeof(float) == 4 && FLT_MANT_DIG == 24 && FLT_MAX_EXP == 128,
                 "Blast f32 reads require binary32");
  uint32_t bits = (uint32_t)input;
  float value;

  memcpy(&value, &bits, sizeof(value));
  if (!isfinite(value)) FAIL(31);
  return pack_float(value);
}

Word bl_float_compare(Word x, Word y) {
  double a = unpack_float(x), b = unpack_float(y);

  return (a > b) - (a < b);
}

Word bl_float_op(SITE, Word op, Word x, Word y) {
  double a = unpack_float(x), b = unpack_float(y);

  switch (op) {
    case '+': return finite_float(HERE, a + b);
    case '-': return finite_float(HERE, a - b);
    case '*': return finite_float(HERE, a * b);
    case '/':
      if (!y) FAIL(3);
      return finite_float(HERE, a / b);
    case '%':
      if (!y) FAIL(3);
      return finite_float(HERE, fmod(a, b));
    default: FAIL(33);
  }
}

Word bl_float_int(SITE, Word x) {
  double value = unpack_float(x);

  // Check before casting. INT64_MAX rounds up to 2^63 in binary64.
  if (value < -0x1p63 || value >= 0x1p63) FAIL(2);
  if (trunc(value) != value) FAIL(32);
  return (Word)value;
}

Word bl_int_float(SITE, Word x) {
  double value = (double)x;

  if (value >= 0x1p63 || (Word)value != x) FAIL(32);
  return pack_float(value);
}

static inline bool decimal_digit(char c) { return c >= '0' && c <= '9'; }

// strtod also accepts whitespace, hex, infinities and NaN. Validate the
// entire decimal spelling, including embedded NUL and a missing exponent.
static bool parse_float(Word input, Word *out) {
  const char *start = TEXT(input), *p = start;
  bool nonzero = false;

  if (*p == '+' || *p == '-') ++p;
  if (!decimal_digit(*p)) return false;
  while (decimal_digit(*p)) nonzero |= *p++ != '0';
  if (*p == '.') {
    ++p;
    if (!decimal_digit(*p)) return false;
    while (decimal_digit(*p)) nonzero |= *p++ != '0';
  }
  if (*p == 'e' || *p == 'E') {
    ++p;
    if (*p == '+' || *p == '-') ++p;
    if (!decimal_digit(*p)) return false;
    while (decimal_digit(*p)) ++p;
  }
  if (p != start + bl_len(input)) return false;

  char *end;
  double value = strtod(start, &end);

  if (end != p || !isfinite(value) || (value == 0.0 && nonzero)) return false;
  *out = pack_float(value);
  return true;
}

Word bl_text_float(SITE, Word input) {
  Word result;

  if (!parse_float(input, &result)) FAIL(31);
  return result;
}

Word rt_parseFloat(SITE, Word input) {
  Word bits;

  if (!parse_float(input, &bits)) return 0;
  Word result = bl_new(0, 1);
  bl_put(result, 0, bits);
  return result;
}

Word bl_decimal_float(SITE, Word x) {
  // Round once from the exact decimal representation. Converting a large
  // numerator and denominator separately can change the nearest result.
  Word text = bl_decimal_text(x);
  Word result;
  bool ok = parse_float(text, &result);

  bl_drop(text);
  if (!ok) FAIL(31);
  return result;
}

Word bl_show_float(Word bits) {
  double value = unpack_float(bits);
  char digits[64];

  if (fabs(value) <= 0x1p53 && trunc(value) == value) return bl_int_text((Word)value);

  // Stop at the first precision that recovers the same binary64 value.
  for (int precision = 1; precision <= 17; ++precision) {
    int length = snprintf(digits, sizeof(digits), "%.*g", precision, value);

    if (length < 1 || (size_t)length >= sizeof(digits)) abort();
    if (strtod(digits, NULL) == value) {
      char *e = strchr(digits, 'e');

      if (e) {
        int exponent = (int)strtol(e + 1, NULL, 10);
        length = (int)(e - digits) + snprintf(e, sizeof(digits) - (e - digits), "e%d", exponent);
      }
      return bl_from_memory(WORD(digits), length);
    }
  }
  abort();
}

Word rt_sqrt(SITE, Word x) { return finite_float(HERE, sqrt(unpack_float(x))); }
Word rt_sin(SITE, Word x) { return finite_float(HERE, sin(unpack_float(x))); }
Word rt_cos(SITE, Word x) { return finite_float(HERE, cos(unpack_float(x))); }
Word rt_tan(SITE, Word x) { return finite_float(HERE, tan(unpack_float(x))); }
Word rt_exp(SITE, Word x) { return finite_float(HERE, exp(unpack_float(x))); }
Word rt_floor(SITE, Word x) { return pack_float(floor(unpack_float(x))); }
Word rt_ceil(SITE, Word x) { return pack_float(ceil(unpack_float(x))); }
Word rt_trunc(SITE, Word x) { return pack_float(trunc(unpack_float(x))); }
Word rt_round(SITE, Word x) { return pack_float(round(unpack_float(x))); }

Word rt_log(SITE, Word x) {
  if (unpack_float(x) <= 0.0) FAIL(33);
  return finite_float(HERE, log(unpack_float(x)));
}

Word rt_log2(SITE, Word x) {
  if (unpack_float(x) <= 0.0) FAIL(33);
  return finite_float(HERE, log2(unpack_float(x)));
}

Word rt_log10(SITE, Word x) {
  if (unpack_float(x) <= 0.0) FAIL(33);
  return finite_float(HERE, log10(unpack_float(x)));
}

Word rt_hypot(SITE, Word x, Word y) {
  return finite_float(HERE, hypot(unpack_float(x), unpack_float(y)));
}

Word rt_pow(SITE, Word x, Word y) {
  if (!x && unpack_float(y) < 0.0) FAIL(3);
  return finite_float(HERE, pow(unpack_float(x), unpack_float(y)));
}

Word rt_atan2(SITE, Word y, Word x) {
  if (!x && !y) FAIL(33);
  return finite_float(HERE, atan2(unpack_float(y), unpack_float(x)));
}
