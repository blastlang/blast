; Immutable byte values and explicit snapshots. Paths are literal byte
; keys. The map never substitutes for a fresh read of the filesystem.
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
declare i64 @pread(i32, ptr, i64, i64)
define internal i64 @rt_readBytes(ptr %f, ptr %s, i64 %file) {
  %fd = call i32 @bl_open(ptr %f, ptr %s, i64 %file, i1 false)
  %bytes = call i64 @bl_read(ptr %f, ptr %s, i32 %fd, i1 true, i64 -2)
  ret i64 %bytes
}
define internal i64 @rt_writeBytes(ptr %f, ptr %s, i64 %file, i64 %data) {
  %out = call i64 @rt_writeText(ptr %f, ptr %s, i64 %file, i64 %data)
  ret i64 %out
}
define internal i64 @rt_fromText(ptr %f, ptr %s, i64 %text) {
  call void @bl_keep(i64 %text)
  ret i64 %text
}
define internal i64 @rt_readStdinBytes(ptr %f, ptr %s) {
  %bytes = call i64 @bl_read(ptr %f, ptr %s, i32 0, i1 false, i64 -2)
  ret i64 %bytes
}
define internal i64 @rt_validUtf8(ptr %f, ptr %s, i64 %bytes) {
  %data = call ptr @bl_data(i64 %bytes)
  %n = call i64 @bl_len(i64 %bytes)
  %valid = call i1 @bl_utf8(ptr %data, i64 %n)
  %result = zext i1 %valid to i64
  ret i64 %result
}
define internal i64 @rt_toText(ptr %f, ptr %s, i64 %bytes) {
  %data = call ptr @bl_data(i64 %bytes)
  %n = call i64 @bl_len(i64 %bytes)
  %valid = call i1 @bl_utf8(ptr %data, i64 %n)
  br i1 %valid, label %ok, label %error
error:
  call void @bl_error(ptr %f, ptr %s, i64 5, i64 0)
  unreachable
ok:
  call void @bl_keep(i64 %bytes)
  ret i64 %bytes
}
define internal i64 @rt_findByte(ptr %f, ptr %s, i64 %data, i64 %byte, i64 %start) {
  %n = call i64 @bl_len(i64 %data)
  %end = icmp ugt i64 %start, %n
  %invalid = icmp ugt i64 %byte, 255
  %bad = or i1 %end, %invalid
  br i1 %bad, label %error, label %find
error:
  call void @bl_error(ptr %f, ptr %s, i64 20, i64 0)
  unreachable
find:
  %base = call ptr @bl_data(i64 %data)
  %first = getelementptr i8, ptr %base, i64 %start
  %value = trunc i64 %byte to i32
  %len = sub i64 %n, %start
  %match = call ptr @memchr(ptr %first, i32 %value, i64 %len)
  %a = ptrtoint ptr %base to i64
  %b = ptrtoint ptr %match to i64
  %delta = sub i64 %b, %a
  %none = icmp eq ptr %match, null
  %answer = select i1 %none, i64 -1, i64 %delta
  ret i64 %answer
}

; The path index uses open addressing. Hashes only select candidate
; buckets. Every hit verifies the key bytes, including after a collision.
define internal i64 @bl_bucket(i64 %key) alwaysinline {
entry:
  %bytes = call ptr @bl_data(i64 %key)
  %len = call i64 @bl_len(i64 %key)
  %small = icmp ult i64 %len, 8
  br i1 %small, label %loop, label %wide
loop:
  %i = phi i64 [0,%entry],[%next,%step]
  %hash = phi i64 [14695981039346656037,%entry],[%mix,%step]
  %done = icmp eq i64 %i, %len
  br i1 %done, label %end, label %step
step:
  %p = getelementptr i8, ptr %bytes, i64 %i
  %byte = load i8, ptr %p
  %value = zext i8 %byte to i64
  %xor = xor i64 %hash, %value
  %mix = mul i64 %xor, 1099511628211
  %next = add i64 %i, 1
  br label %loop
end:
  ret i64 %hash
wide:
  %last = sub i64 %len, 8
  br label %blocks
blocks:
  %at = phi i64 [0,%wide],[%advance,%more]
  %prior = phi i64 [%len,%wide],[%combined,%more]
  %full = icmp ult i64 %at, %last
  br i1 %full, label %more, label %tail
more:
  %source = getelementptr i8, ptr %bytes, i64 %at
  %chunk = load i64, ptr %source, align 1
  %bits = xor i64 %prior, %chunk
  %combined = mul i64 %bits, 11400714819323198485
  %advance = add i64 %at, 8
  br label %blocks
tail:
  %finish = getelementptr i8, ptr %bytes, i64 %last
  %word = load i64, ptr %finish, align 1
  %both = xor i64 %word, %prior
  %mixed = mul i64 %both, 11400714819323198485
  %hi = lshr i64 %mixed, 32
  %folded = xor i64 %mixed, %hi
  %final = mul i64 %folded, 11400714819323198485
  %index = lshr i64 %final, 32
  %result = xor i64 %final, %index
  ret i64 %result
}
define internal i1 @bl_same_path(i64 %a, i64 %b) alwaysinline {
  %same = icmp eq i64 %a, %b
  br i1 %same, label %equal, label %length
equal:
  ret i1 true
length:
  %n = call i64 @bl_len(i64 %a)
  %m = call i64 @bl_len(i64 %b)
  %match = icmp eq i64 %n, %m
  br i1 %match, label %compare, label %different
different:
  ret i1 false
compare:
  %x = call ptr @bl_data(i64 %a)
  %y = call ptr @bl_data(i64 %b)
  %width = sub i64 %n, 16
  %medium = icmp ule i64 %width, 16
  br i1 %medium, label %blocks, label %short
blocks:
  %p = getelementptr i8, ptr %x, i64 %width
  %q = getelementptr i8, ptr %y, i64 %width
  %h1 = load i128, ptr %x, align 1
  %h2 = load i128, ptr %y, align 1
  %t1 = load i128, ptr %p, align 1
  %t2 = load i128, ptr %q, align 1
  %left = xor i128 %h1, %h2
  %right = xor i128 %t1, %t2
  %diff = or i128 %left, %right
  %ok = icmp eq i128 %diff, 0
  ret i1 %ok
short:
  %leftover = sub i64 %n, 8
  %small = icmp ult i64 %leftover, 8
  br i1 %small, label %words, label %fallback
words:
  %pa = getelementptr i8, ptr %x, i64 %leftover
  %pb = getelementptr i8, ptr %y, i64 %leftover
  %first = load i64, ptr %x, align 1
  %second = load i64, ptr %y, align 1
  %last = load i64, ptr %pa, align 1
  %other = load i64, ptr %pb, align 1
  %prefix = xor i64 %first, %second
  %suffix = xor i64 %last, %other
  %combined = or i64 %prefix, %suffix
  %identical = icmp eq i64 %combined, 0
  ret i1 %identical
fallback:
  %test = call i32 @memcmp(ptr %x, ptr %y, i64 %n)
  %identity = icmp eq i32 %test, 0
  ret i1 %identity
}
define internal ptr @bl_probe(i64 %map, i64 %key) {
entry:
  %names = call i64 @bl_get(i64 %map, i64 0)
  %table = call i64 @bl_get(i64 %map, i64 2)
  %count = call i64 @bl_len(i64 %table)
  %mask = sub i64 %count, 1
  %hash = call i64 @bl_bucket(i64 %key)
  br label %loop
loop:
  %i = phi i64 [%hash,%entry],[%next,%verify]
  %index = and i64 %i, %mask
  %slot = call ptr @bl_slot(i64 %table, i64 %index)
  %id = load i64, ptr %slot
  %empty = icmp eq i64 %id, 0
  br i1 %empty, label %done, label %verify
verify:
  %k = sub i64 %id, 1
  %name = call i64 @bl_get(i64 %names, i64 %k)
  %same = call i1 @bl_same_path(i64 %name, i64 %key)
  %next = add i64 %i, 1
  br i1 %same, label %done, label %loop
done:
  ret ptr %slot
}
define internal i64 @bl_load_files(ptr %f, ptr %s, i64 %names, i64 %kind) {
entry:
  %n = call i64 @bl_len(i64 %names)
  %needed = shl i64 %n, 1
  br label %capacity
capacity:
  %cap = phi i64 [2,%entry],[%twice,%capacity]
  %twice = shl i64 %cap, 1
  %enough = icmp uge i64 %cap, %needed
  br i1 %enough, label %init, label %capacity
init:
  %table = call i64 @bl_new(i64 0, i64 %cap)
  %size = shl i64 %cap, 3
  %data = call ptr @bl_data(i64 %table)
  call void @llvm.memset.p0.i64(ptr %data, i8 0, i64 %size, i1 false)
  %values = call i64 @bl_new(i64 1, i64 %n)
  %map = call i64 @bl_new(i64 1, i64 3)
  call void @bl_keep(i64 %names)
  call void @bl_put(i64 %map, i64 0, i64 %names)
  call void @bl_put(i64 %map, i64 1, i64 %values)
  call void @bl_put(i64 %map, i64 2, i64 %table)
  br label %loop
loop:
  %i = phi i64 [0,%init],[%next,%file]
  %more = icmp ult i64 %i, %n
  br i1 %more, label %lookup, label %done
lookup:
  %name = call i64 @bl_get(i64 %names, i64 %i)
  %p = call ptr @bl_probe(i64 %map, i64 %name)
  %key = load i64, ptr %p
  %free = icmp eq i64 %key, 0
  br i1 %free, label %file, label %duplicate
duplicate:
  call void @bl_error(ptr %f, ptr %s, i64 19, i64 0)
  unreachable
file:
  %fd = call i32 @bl_open(ptr %f, ptr %s, i64 %name, i1 false)
  %contents = call i64 @bl_read(ptr %f, ptr %s, i32 %fd, i1 true, i64 %kind)
  %next = add i64 %i, 1
  store i64 %next, ptr %p
  call void @bl_put(i64 %values, i64 %i, i64 %contents)
  br label %loop
done:
  ret i64 %map
}
define internal i64 @rt_loadTextFiles(ptr %f, ptr %s, i64 %names) {
  %map = call i64 @bl_load_files(ptr %f, ptr %s, i64 %names, i64 -1)
  ret i64 %map
}
define internal i64 @rt_loadFiles(ptr %f, ptr %s, i64 %names) {
  %map = call i64 @bl_load_files(ptr %f, ptr %s, i64 %names, i64 -2)
  ret i64 %map
}
define internal i64 @rt_hasFile(ptr %f, ptr %s, i64 %map, i64 %name) {
  %slot = call ptr @bl_probe(i64 %map, i64 %name)
  %id = load i64, ptr %slot
  %found = icmp ne i64 %id, 0
  %bit = zext i1 %found to i64
  ret i64 %bit
}
define internal i64 @rt_hasTextFile(ptr %f, ptr %s, i64 %map, i64 %name) {
  %bit = call i64 @rt_hasFile(ptr %f, ptr %s, i64 %map, i64 %name)
  ret i64 %bit
}
define internal i64 @bl_file_count(ptr %f, ptr %s, i64 %map) {
  %names = call i64 @bl_get(i64 %map, i64 0)
  %len = call i64 @bl_len(i64 %names)
  ret i64 %len
}
; Integer keys preserve the input order and skip hashing. Match bl_lookup's
; owned result even when indexing a temporary snapshot.
define internal i64 @bl_file_at(ptr %f, ptr %s, i64 %map, i64 %index) alwaysinline {
  %values = call i64 @bl_get(i64 %map, i64 1)
  %item = call i64 @bl_at(ptr %f, ptr %s, i64 %values, i64 %index)
  call void @bl_keep(i64 %item)
  ret i64 %item
}
define internal i64 @bl_lookup(ptr %f, ptr %s, i64 %map, i64 %name) {
  %slot = call ptr @bl_probe(i64 %map, i64 %name)
  %id = load i64, ptr %slot
  %empty = icmp eq i64 %id, 0
  br i1 %empty, label %error, label %found
error:
  call void @bl_error(ptr %f, ptr %s, i64 18, i64 0)
  unreachable
found:
  %values = call i64 @bl_get(i64 %map, i64 1)
  %i = sub i64 %id, 1
  %data = call i64 @bl_get(i64 %values, i64 %i)
  call void @bl_keep(i64 %data)
  ret i64 %data
}

; Read an exact byte range. Validate against the size and check the actual
; number of bytes returned in case the file shrinks between the two calls.
define internal i64 @rt_readRange(ptr %f, ptr %s, i64 %path, i64 %offset, i64 %count) {
entry:
  %fd = call i32 @bl_open(ptr %f, ptr %s, i64 %path, i1 false)
  %size = call i64 @lseek(i32 %fd, i64 0, i32 2)
  %unseekable = icmp slt i64 %size, 0
  %badOffset = icmp ugt i64 %offset, %size
  %available = sub i64 %size, %offset
  %badCount = icmp ugt i64 %count, %available
  %badBounds = or i1 %badOffset, %badCount
  %bad = or i1 %badBounds, %unseekable
  br i1 %bad, label %error, label %alloc
alloc:
  %out = call i64 @bl_new(i64 -2, i64 %count)
  %data = call ptr @bl_data(i64 %out)
  br label %loop
loop:
  %i = phi i64 [0,%alloc],[%next,%step]
  %done = icmp eq i64 %i, %count
  br i1 %done, label %finish, label %request
request:
  %start = add i64 %offset, %i
  %p = getelementptr i8, ptr %data, i64 %i
  %left = sub i64 %count, %i
  %large = icmp ugt i64 %left, 1073741824
  %limit = select i1 %large, i64 1073741824, i64 %left
  br label %read
read:
  %n = call i64 @pread(i32 %fd, ptr %p, i64 %limit, i64 %start)
  %empty = icmp eq i64 %n, 0
  %failed = icmp slt i64 %n, 0
  br i1 %failed, label %retry, label %step
retry:
  %again = call i1 @bl_interrupted()
  br i1 %again, label %read, label %error
step:
  %next = add i64 %i, %n
  br i1 %empty, label %error, label %loop
finish:
  call i32 @close(i32 %fd)
  ret i64 %out
error:
  call i32 @close(i32 %fd)
  call void @bl_error(ptr %f, ptr %s, i64 20, i64 0)
  unreachable
}

; A raw subsequence search can return as soon as a match is complete.
; Retain enough of the previous chunk to catch cross-boundary matches.
declare void @llvm.memmove.p0.p0.i64(ptr,ptr,i64,i1)
define internal i64 @rt_fileContains(ptr %f, ptr %s, i64 %path, i64 %needle) {
entry:
  %fd = call i32 @bl_open(ptr %f, ptr %s, i64 %path, i1 false)
  %m = call i64 @bl_len(i64 %needle)
  %text = call ptr @bl_data(i64 %needle)
  %empty = icmp eq i64 %m, 0
  br i1 %empty, label %any, label %allocate
any:
  call i32 @close(i32 %fd)
  ret i64 1
allocate:
  %large = icmp ugt i64 %m, 65536
  %batch = select i1 %large, i64 %m, i64 65536
  %huge = icmp ugt i64 %batch, 1073741824
  %chunk = select i1 %huge, i64 1073741824, i64 %batch
  %overlap = sub i64 %m, 1
  %cap = add i64 %chunk, %overlap
  %buf = call i64 @bl_new(i64 -2, i64 %cap)
  %data = call ptr @bl_data(i64 %buf)
  br label %loop
loop:
  %carry = phi i64 [0,%allocate],[%next,%save]
  %p = getelementptr i8, ptr %data, i64 %carry
  br label %read
read:
  %n = call i64 @read(i32 %fd, ptr %p, i64 %chunk)
  %error = icmp slt i64 %n, 0
  br i1 %error, label %retry, label %ok
retry:
  %again = call i1 @bl_interrupted()
  br i1 %again, label %read, label %failed
failed:
  call i32 @close(i32 %fd)
  call void @bl_error(ptr %f, ptr %s, i64 7, i64 0)
  unreachable
ok:
  %eof = icmp eq i64 %n, 0
  br i1 %eof, label %finish, label %search
search:
  %size = add i64 %carry, %n
  %match = call ptr @memmem(ptr %data, i64 %size, ptr %text, i64 %m)
  %found = icmp ne ptr %match, null
  br i1 %found, label %finish, label %save
save:
  %small = icmp ult i64 %size, %overlap
  %next = select i1 %small, i64 %size, i64 %overlap
  %offset = sub i64 %size, %next
  %from = getelementptr i8, ptr %data, i64 %offset
  call void @llvm.memmove.p0.p0.i64(ptr %data, ptr %from, i64 %next, i1 false)
  br label %loop
finish:
  %result = phi i64 [0,%ok],[1,%search]
  call i32 @close(i32 %fd)
  call void @bl_drop(i64 %buf)
  ret i64 %result
}
