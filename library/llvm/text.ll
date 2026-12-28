; Text always has a byte length, may contain NUL, and carries a spare NUL
; terminator for validated paths. The extra byte is outside the Blast value.
define internal i64 @bl_text(ptr %src, i64 %n) {
  %word = call i64 @bl_new(i64 -1, i64 %n)
  %dst = call ptr @bl_data(i64 %word)
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 %n, i1 false)
  ret i64 %word
}
define internal i64 @bl_concat(i64 %a, i64 %b) {
  %n = call i64 @bl_len(i64 %a)
  %m = call i64 @bl_len(i64 %b)
  %size = add i64 %n, %m
  %out = call i64 @bl_new(i64 -1, i64 %size)
  %to = call ptr @bl_data(i64 %out)
  %x = call ptr @bl_data(i64 %a)
  %y = call ptr @bl_data(i64 %b)
  %next = getelementptr i8, ptr %to, i64 %n
  call void @llvm.memcpy.p0.p0.i64(ptr %to, ptr %x, i64 %n, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %next, ptr %y, i64 %m, i1 false)
  ret i64 %out
}
define internal void @bl_append(ptr %slot, i64 %tail) {
  %len = call i64 @bl_len(i64 %tail)
  %old = load i64, ptr %slot
  %self = icmp eq i64 %old, %tail
  %value = call i64 @bl_reserve(ptr %slot, i64 %len)
  %other = select i1 %self, i64 %value, i64 %tail
  %from = call ptr @bl_data(i64 %other)
  %n = call i64 @bl_len(i64 %value)
  %base = call ptr @bl_data(i64 %value)
  %to = getelementptr i8, ptr %base, i64 %n
  call void @llvm.memcpy.p0.p0.i64(ptr %to, ptr %from, i64 %len, i1 false)
  %end = getelementptr i8, ptr %to, i64 %len
  store i8 0, ptr %end
  %size = add i64 %n, %len
  call void @bl_size(i64 %value, i64 %size)
  ret void
}
define internal i64 @bl_int_text(i64 %value) {
  %buf = alloca [24 x i8], align 8
  %neg = icmp slt i64 %value, 0
  %abs = sub i64 0, %value
  %num = select i1 %neg, i64 %abs, i64 %value
  br label %loop
loop:
  %i = phi i64 [23,%0],[%prev,%loop]
  %x = phi i64 [%num,%0],[%q,%loop]
  %q = udiv i64 %x, 10
  %r = urem i64 %x, 10
  %byte = trunc i64 %r to i8
  %ascii = add i8 %byte, 48
  %p = getelementptr i8, ptr %buf, i64 %i
  store i8 %ascii, ptr %p
  %prev = sub i64 %i, 1
  %more = icmp ne i64 %q, 0
  br i1 %more, label %loop, label %end
end:
  %sign = getelementptr i8, ptr %buf, i64 %prev
  store i8 45, ptr %sign
  %start = select i1 %neg, i64 %prev, i64 %i
  %from = getelementptr i8, ptr %buf, i64 %start
  %len = sub i64 24, %start
  %out = call i64 @bl_text(ptr %from, i64 %len)
  ret i64 %out
}

; Parse into an unsigned magnitude to include the full signed range.
define internal i64 @bl_int(ptr %f, ptr %s, i64 %text) {
  %n = call i64 @bl_len(i64 %text)
  %data = call ptr @bl_data(i64 %text)
  %first = load i8, ptr %data
  %negative = icmp eq i8 %first, 45
  %start = zext i1 %negative to i64
  %limit = select i1 %negative, i64 8, i64 7
  %empty = icmp eq i64 %n, %start
  br i1 %empty, label %error, label %loop
loop:
  %i = phi i64 [%start,%0],[%next,%step]
  %value = phi i64 [0,%0],[%sum,%step]
  %p = getelementptr i8, ptr %data, i64 %i
  %c = load i8, ptr %p
  %byte = sub i8 %c, 48
  %digit = zext i8 %byte to i64
  %bad = icmp ugt i64 %digit, 9
  %big = icmp ugt i64 %value, 922337203685477580
  %close = icmp eq i64 %value, 922337203685477580
  %tooMuch = icmp ugt i64 %digit, %limit
  %over = and i1 %close, %tooMuch
  %err = or i1 %bad, %big
  %stop = or i1 %over, %err
  br i1 %stop, label %error, label %step
step:
  %times = mul i64 %value, 10
  %sum = add i64 %times, %digit
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %n
  br i1 %more, label %loop, label %end
end:
  %neg = sub i64 0, %sum
  %result = select i1 %negative, i64 %neg, i64 %sum
  ret i64 %result
error:
  call void @bl_error(ptr %f, ptr %s, i64 4, i64 0)
  unreachable
}

define internal i64 @rt_byteLength(ptr %f, ptr %s, i64 %text) alwaysinline {
  %len = call i64 @bl_len(i64 %text)
  ret i64 %len
}
define internal i64 @rt_byteAt(ptr %f, ptr %s, i64 %text, i64 %index) alwaysinline {
  %n = call i64 @bl_len(i64 %text)
  %valid = icmp ult i64 %index, %n
  br i1 %valid, label %ok, label %error
error:
  call void @bl_error(ptr %f, ptr %s, i64 1, i64 0)
  unreachable
ok:
  %data = call ptr @bl_data(i64 %text)
  %pos = getelementptr i8, ptr %data, i64 %index
  %c = load i8, ptr %pos
  %v = zext i8 %c to i64
  ret i64 %v
}
define internal i1 @bl_boundary(i64 %text, i64 %index) {
  %n = call i64 @bl_len(i64 %text)
  %ok = icmp ule i64 %index, %n
  br i1 %ok, label %check, label %bad
check:
  %data = call ptr @bl_data(i64 %text)
  %pos = getelementptr i8, ptr %data, i64 %index
  %c = load i8, ptr %pos
  %top = and i8 %c, 192
  %safe = icmp ne i8 %top, 128
  ret i1 %safe
bad:
  ret i1 false
}

define internal i64 @rt_sliceBytes(ptr %f, ptr %s, i64 %text, i64 %from, i64 %to) {
  %l = call i1 @bl_boundary(i64 %text, i64 %from)
  %r = call i1 @bl_boundary(i64 %text, i64 %to)
  %order = icmp ule i64 %from, %to
  %valid = and i1 %l, %r
  %ok = and i1 %valid, %order
  br i1 %ok, label %slice, label %error
error:
  call void @bl_error(ptr %f, ptr %s, i64 6, i64 0)
  unreachable
slice:
  %n = sub i64 %to, %from
  %data = call ptr @bl_data(i64 %text)
  %p = getelementptr i8, ptr %data, i64 %from
  %copy = call i64 @bl_text(ptr %p, i64 %n)
  ret i64 %copy
}
define internal i64 @rt_findText(ptr %f, ptr %s, i64 %text, i64 %needle, i64 %start) {
  %valid = call i1 @bl_boundary(i64 %text, i64 %start)
  br i1 %valid, label %length, label %error
error:
  call void @bl_error(ptr %f, ptr %s, i64 6, i64 0)
  unreachable
length:
  %m = call i64 @bl_len(i64 %needle)
  %empty = icmp eq i64 %m, 0
  br i1 %empty, label %initial, label %search
initial:
  ret i64 %start
search:
  %n = call i64 @bl_len(i64 %text)
  %bytes = sub i64 %n, %start
  %data = call ptr @bl_data(i64 %text)
  %p = getelementptr i8, ptr %data, i64 %start
  %q = call ptr @bl_data(i64 %needle)
  %where = call ptr @memmem(ptr %p, i64 %bytes, ptr %q, i64 %m)
  %before = ptrtoint ptr %data to i64
  %after = ptrtoint ptr %where to i64
  %index = sub i64 %after, %before
  %miss = icmp eq ptr %where, null
  %result = select i1 %miss, i64 -1, i64 %index
  ret i64 %result
}
define internal i64 @rt_split(ptr %f, ptr %s, i64 %text, i64 %sep) {
  %n = call i64 @bl_len(i64 %sep)
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %error, label %ok
error:
  call void @bl_error(ptr %f, ptr %s, i64 15, i64 0)
  unreachable
ok:
  %values = call i64 @bl_split(ptr %f, ptr %s, i64 %text, i64 %sep)
  ret i64 %values
}
define internal i64 @rt_replaceAll(ptr %f, ptr %s, i64 %text, i64 %pattern, i64 %with) {
  %n = call i64 @bl_len(i64 %pattern)
  %empty = icmp eq i64 %n, 0
  br i1 %empty, label %error, label %ok
error:
  call void @bl_error(ptr %f, ptr %s, i64 15, i64 0)
  unreachable
ok:
  %value = call i64 @bl_replace(ptr %f, ptr %s, i64 %text, i64 %pattern, i64 %with)
  ret i64 %value
}

define internal i64 @rt_codePoint(ptr %f, ptr %s, i64 %scalar) {
  %big = icmp ugt i64 %scalar, 1114111
  %offset = sub i64 %scalar, 55296
  %surrogate = icmp ult i64 %offset, 2048
  %bad = or i1 %big, %surrogate
  br i1 %bad, label %error, label %encode
error:
  call void @bl_error(ptr %f, ptr %s, i64 5, i64 0)
  unreachable
encode:
  %one = icmp ult i64 %scalar, 128
  %two = icmp ult i64 %scalar, 2048
  %three = icmp ult i64 %scalar, 65536
  %a = select i1 %three, i64 3, i64 4
  %b = select i1 %two, i64 2, i64 %a
  %n = select i1 %one, i64 1, i64 %b
  %mask3 = select i1 %three, i8 224, i8 240
  %mask2 = select i1 %two, i8 192, i8 %mask3
  %mask = select i1 %one, i8 0, i8 %mask2
  %word = call i64 @bl_new(i64 -1, i64 %n)
  %data = call ptr @bl_data(i64 %word)
  %last = sub i64 %n, 1
  br label %loop
loop:
  %i = phi i64 [%last,%encode],[%prev,%tail]
  %value = phi i64 [%scalar,%encode],[%rest,%tail]
  %byte = trunc i64 %value to i8
  %first = icmp eq i64 %i, 0
  br i1 %first, label %head, label %tail
tail:
  %lower = and i8 %byte, 63
  %encoded = or i8 %lower, 128
  %p = getelementptr i8, ptr %data, i64 %i
  store i8 %encoded, ptr %p
  %rest = lshr i64 %value, 6
  %prev = sub i64 %i, 1
  br label %loop
head:
  %leading = or i8 %byte, %mask
  store i8 %leading, ptr %data
  ret i64 %word
}
