Word rt_bitAnd(SITE, Word x, Word y) { return x & y; }
Word rt_bitOr(SITE, Word x, Word y) { return x | y; }
Word rt_bitXor(SITE, Word x, Word y) { return x ^ y; }

Word rt_shiftLeft(SITE, Word x, Word bits) {
  if ((UWord)bits >= 64) FAIL(50);
  return (Word)((UWord)x << bits);
}

Word rt_shiftRight(SITE, Word x, Word bits) {
  if ((UWord)bits >= 64) FAIL(50);
  return (Word)((UWord)x >> bits);
}

Word bl_add(SITE, Word x, Word y) {
  Word result;

  if (__builtin_add_overflow(x, y, &result)) FAIL(2);

  return result;
}

Word bl_sub(SITE, Word x, Word y) {
  Word result;

  if (__builtin_sub_overflow(x, y, &result)) FAIL(2);

  return result;
}

Word bl_mul(SITE, Word x, Word y) {
  Word result;

  if (__builtin_mul_overflow(x, y, &result)) FAIL(2);

  return result;
}

Word bl_rem(SITE, Word x, Word y) {
  if (!y) FAIL(3);

  return y == -1 ? 0 : x % y;
}

Word rt_quotient(SITE, Word x, Word y) {
  if (!y) FAIL(3);
  if (x == INT64_MIN && y == -1) FAIL(2);

  return x / y;
}

Word rt_abs(SITE, Word x) {
  return x < 0 ? bl_sub(HERE, 0, x) : x;
}

// A local result lives in six caller-owned words. Use the immutable
// buffer layout, so all readers see the usual numerator and denominator.
_Static_assert(sizeof(Buffer) == 4 * sizeof(Word), "Unexpected number header size");

Word bl_fraction_into(Word numerator, Word denominator, Word result) {
  if (result) *buffer(result) = (Buffer){-1, 2, 2, 0};
  else result = bl_new(0, 2);

  bl_put(result, 0, numerator);
  bl_put(result, 1, denominator);
  return result;
}

Word bl_fraction(Word numerator, Word denominator) {
  return bl_fraction_into(numerator, denominator, 0);
}

Word bl_neg_into(SITE, Word value, Word result) {
  return bl_fraction_into(bl_sub(HERE, 0, bl_get(value, 0)), bl_get(value, 1), result);
}

Word bl_neg(SITE, Word value) {
  return bl_neg_into(HERE, value, 0);
}

Word bl_compare(Word x, Word y) {
  Wide a = (Wide)bl_get(x, 0) * bl_get(y, 1);
  Wide b = (Wide)bl_get(x, 1) * bl_get(y, 0);

  return (a > b) - (a < b);
}

#define DECIMAL_SCALE INT64_C(1000000000000000000)

static Wide magnitude(Wide n) { return n < 0 ? -n : n; }

static Word normalize(SITE, Wide n, Wide d, bool decimal, Word result) {
  if (!d) FAIL(3);

  Wide x = magnitude(n), y = magnitude(d);

  while (y) {
    Wide rem = x % y;

    x = y;
    y = rem;
  }

  n /= x;
  d /= x;

  if (d < 0) {
    n = -n;
    d = -d;
  }

  if (decimal && DECIMAL_SCALE % d != 0) FAIL(16);
  if (n < INT64_MIN || n > INT64_MAX || d > INT64_MAX) FAIL(2);

  return bl_fraction_into(n, d, result);
}

// Cross products fit in Wide. Divide before narrowing so that a large
// intermediate ratio can still give a small whole count.
Word bl_quotient(SITE, Word x, Word y) {
  Wide top = (Wide)bl_get(x, 0) * bl_get(y, 1);
  Wide bottom = (Wide)bl_get(x, 1) * bl_get(y, 0);

  if (!bottom) FAIL(3);

  Wide result = top / bottom;
  if (result < INT64_MIN || result > INT64_MAX) FAIL(2);
  return (Word)result;
}

Word bl_exact_into(SITE, Word op, Word x, Word y, Word decimal, Word result) {
  Wide a = bl_get(x, 0), b = bl_get(x, 1);
  Wide c = bl_get(y, 0), d = bl_get(y, 1);

  switch (op) {
    case '+': return normalize(HERE, a * d + b * c, b * d, decimal, result);
    case '-': return normalize(HERE, a * d - b * c, b * d, decimal, result);
    case '*': return normalize(HERE, a * c, b * d, decimal, result);
    case '/': return normalize(HERE, a * d, b * c, decimal, result);
    case '%':
      if (!c) FAIL(3);
      return normalize(HERE, (a * d) % (b * c), b * d, decimal, result);
    default: FAIL(2);
  }
}

Word bl_exact(SITE, Word op, Word x, Word y, Word decimal) {
  return bl_exact_into(HERE, op, x, y, decimal, 0);
}

Word bl_round_into(SITE, Word x, Word y, Word places, Word mode, Word result) {
  Wide top = (Wide)bl_get(x, 0) * bl_get(y, 1);
  Wide bottom = (Wide)bl_get(x, 1) * bl_get(y, 0);

  if (!bottom) FAIL(3);
  if ((UWord)places > 18) FAIL(2);

  bool negative = (top < 0) != (bottom < 0);
  Wide n = magnitude(top), d = magnitude(bottom);
  Wide whole = n / d, rem = n % d, scale = 1;

  if (whole > (Wide)INT64_MAX + negative) FAIL(2);

  // Each cross product fits in 126 bits. Accumulate ten remainders
  // with a reduction after each addition so even the last digit fits.
  for (Word i = 0; i < places; ++i) {
    Wide reduced = 0;

    whole *= 10;
    scale *= 10;

    for (int j = 0; j < 10; ++j) {
      reduced += rem;

      if (reduced >= d) {
        reduced -= d;
        whole++;
      }
    }

    rem = reduced;
  }

  if ((mode == 0 && (2 * rem > d || (2 * rem == d && (whole & 1)))) ||
      (mode == 1 && 2 * rem >= d) ||
      (mode == 3 && negative && rem) ||
      (mode == 4 && !negative && rem)) ++whole;

  return normalize(HERE, negative ? -whole : whole, scale, true, result);
}

Word bl_round(SITE, Word x, Word y, Word places, Word mode) {
  return bl_round_into(HERE, x, y, places, mode, 0);
}

Word bl_decimal_text(Word x) {
  Word n = bl_get(x, 0), d = bl_get(x, 1);
  char digits[64];

  if (d == 1) return bl_int_text(n);

  if (DECIMAL_SCALE % d) {
    int size = snprintf(digits, sizeof(digits), "%" PRId64 "/%" PRId64, n, d);

    return bl_text(digits, size);
  }

  UWord value = n < 0 ? -(UWord)n : (UWord)n;
  UWord rem = value % d;
  int size = snprintf(digits, sizeof(digits), "%s%" PRIu64 ".", n < 0 ? "-" : "", value / d);

  while (rem) {
    rem *= 10;
    digits[size++] = '0' + rem / d;
    rem %= d;
  }

  return bl_text(digits, size);
}
