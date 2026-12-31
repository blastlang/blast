#include <zlib.h>

Word bl_inflate_zip(SITE, Word data, Word at, Word length, Word expected) {
  if ((UWord)at > (UWord)bl_len(data) || (UWord)length > (UWord)(bl_len(data) - at) ||
      length > UINT_MAX || (UWord)expected > 64u * 1024 * 1024) FAIL(34);

  z_stream stream = {0};
  Word out = bl_new(-2, expected);

  stream.next_in = (Bytef *)(TEXT(data) + at);
  stream.avail_in = (uInt)length;
  stream.next_out = (Bytef *)TEXT(out);
  // The buffer's trailing byte allows zlib to signal a size mismatch
  // even for an empty DEFLATE stream. It is never exposed as content.
  stream.avail_out = (uInt)expected + 1;

  if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) {
    bl_drop(out);
    FAIL(34);
  }

  int status = inflate(&stream, Z_FINISH);
  int cleanup = inflateEnd(&stream);

  if (status != Z_STREAM_END || cleanup != Z_OK || stream.total_in != (uLong)length ||
      stream.total_out != (uLong)expected) {
    bl_drop(out);
    FAIL(34);
  }

  return out;
}

Word bl_crc32(SITE, Word input) {
  if ((UWord)bl_len(input) > UINT_MAX) FAIL(34);

  return crc32(0, (Bytef *)TEXT(input), (uInt)bl_len(input));
}

// PDF FlateDecode uses a zlib stream with no declared output length.
// Stop after at most one byte beyond the remaining document allowance.
Word bl_inflate_pdf(SITE, Word data, Word limit) {
  if (bl_len(data) > UINT_MAX || (UWord)limit > 16u * 1024 * 1024) FAIL(36);

  z_stream stream = {0};
  stream.next_in = (Bytef *)TEXT(data);
  stream.avail_in = (uInt)bl_len(data);
  if (inflateInit(&stream) != Z_OK) FAIL(36);

  Word out = bl_new(-2, 0);
  int status;

  do {
    Word used = bl_len(out);
    Word room = limit + 1 - used;

    if (room > 32768) room = 32768;
    bl_reserve(WORD(&out), room);
    stream.next_out = (Bytef *)(TEXT(out) + used);
    stream.avail_out = (uInt)room;
    status = inflate(&stream, Z_NO_FLUSH);
    buffer(out)->length = (Word)stream.total_out;
  } while (status == Z_OK && bl_len(out) <= limit);

  int cleanup = inflateEnd(&stream);
  if (status != Z_STREAM_END || cleanup != Z_OK || bl_len(out) > limit) {
    bl_drop(out);
    FAIL(36);
  }

  TEXT(out)[bl_len(out)] = 0;
  return out;
}
