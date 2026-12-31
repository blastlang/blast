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

Word bl_float_op(SITE, Word op, Word x, Word y) {
  double a = unpack_float(x), b = unpack_float(y);

  switch (op) {
    case '+': return finite_float(HERE, a + b);
    case '-': return finite_float(HERE, a - b);
    case '*': return finite_float(HERE, a * b);
    case '/':
      if (!y) FAIL(3);
      return finite_float(HERE, a / b);
    default: FAIL(33);
  }
}

Word rt_sqrt(SITE, Word x) { return finite_float(HERE, sqrt(unpack_float(x))); }
Word rt_sin(SITE, Word x) { return finite_float(HERE, sin(unpack_float(x))); }
Word rt_cos(SITE, Word x) { return finite_float(HERE, cos(unpack_float(x))); }
Word rt_tan(SITE, Word x) { return finite_float(HERE, tan(unpack_float(x))); }
Word rt_exp(SITE, Word x) { return finite_float(HERE, exp(unpack_float(x))); }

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
