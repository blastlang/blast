; A sized POSIX interface. No stdio stream, implicit charset conversion or
; second whole-file staging buffer. Only readText validates the byte span.
declare i32 @open(ptr, i32, ...)
declare i32 @close(i32)
declare i64 @lseek(i32, i64, i32)
declare i64 @read(i32, ptr, i64)
declare i64 @write(i32, ptr, i64)

define internal i64 @rt_monotonicNanos(ptr %f, ptr %s) {
  %ns = call i64 @bl_clock_ns()
  %ok = icmp sge i64 %ns, 0
  br i1 %ok, label %get, label %err
get:
  ret i64 %ns
err:
  call void @bl_error(ptr %f, ptr %s, i64 17, i64 0)
  unreachable
}

define internal i32 @bl_open(ptr %f, ptr %s, i64 %path, i1 %output) {
  %data = call ptr @bl_data(i64 %path)
  %len = call i64 @bl_len(i64 %path)
  %z = call ptr @memchr(ptr %data, i32 0, i64 %len)
  %flag = load i32, ptr @bl_create
  %rd = load i32, ptr @bl_readonly
  %flags = select i1 %output, i32 %flag, i32 %rd
  %valid = icmp eq ptr %z, null
  br i1 %valid, label %attempt, label %error
attempt:
  %fd = call i32 (ptr, i32, ...) @open(ptr %data, i32 %flags, i32 384)
  %bad = icmp slt i32 %fd, 0
  br i1 %bad, label %check, label %opened
check:
  %again = call i1 @bl_interrupted()
  br i1 %again, label %attempt, label %error
opened:
  ret i32 %fd
error:
  %kind = select i1 %output, i64 8, i64 7
  call void @bl_error(ptr %f, ptr %s, i64 %kind, i64 0)
  unreachable
}

; Read directly into the managed allocation. Once a file fills the first
; block, use a seekable file's length as a hint only. Always read to EOF,
; including streams, growing files and files shortened since the hint.
define internal i64 @bl_read(ptr %f, ptr %s, i32 %fd, i1 %owned, i64 %kind) {
entry:
  %slot = alloca i64
  %buf = call i64 @bl_new(i64 %kind, i64 8192)
  call void @bl_size(i64 %buf, i64 0)
  store i64 %buf, ptr %slot
  br label %loop
loop:
  %word = load i64, ptr %slot
  %len = call i64 @bl_len(i64 %word)
  %cap = call i64 @bl_header(i64 %word, i64 2)
  %room = sub i64 %cap, %len
  %full = icmp eq i64 %room, 0
  br i1 %full, label %grow, label %request
grow:
  %first = icmp eq i64 %cap, 8192
  %regular = and i1 %first, %owned
  br i1 %regular, label %seek, label %resize
seek:
  %end = call i64 @lseek(i32 %fd, i64 0, i32 2)
  %possible = icmp sge i64 %end, 0
  br i1 %possible, label %restore, label %resize
restore:
  %reset = call i64 @lseek(i32 %fd, i64 %len, i32 0)
  %ok = icmp eq i64 %reset, %len
  %change = sub i64 %end, %len
  %hint = add i64 %change, 1
  %good = icmp ult i64 %change, 1073741824
  %want = select i1 %good, i64 %hint, i64 1
  br i1 %ok, label %resize, label %failure
resize:
  %more = phi i64 [1,%grow],[1,%seek],[%want,%restore]
  %bigger = call i64 @bl_reserve(ptr %slot, i64 %more)
  br label %loop
request:
  %data = call ptr @bl_data(i64 %word)
  %pos = getelementptr i8, ptr %data, i64 %len
  %large = icmp ugt i64 %room, 1073741824
  %amount = select i1 %large, i64 1073741824, i64 %room
  %n = call i64 @read(i32 %fd, ptr %pos, i64 %amount)
  %eof = icmp eq i64 %n, 0
  br i1 %eof, label %finish, label %check
check:
  %error = icmp slt i64 %n, 0
  br i1 %error, label %retry, label %received
retry:
  %again = call i1 @bl_interrupted()
  br i1 %again, label %loop, label %failure
received:
  %next = add i64 %len, %n
  call void @bl_size(i64 %word, i64 %next)
  br label %loop
finish:
  store i8 0, ptr %pos
  br i1 %owned, label %close, label %test
close:
  %result = call i32 @close(i32 %fd)
  %success = icmp eq i32 %result, 0
  br i1 %success, label %test, label %ioerr
test:
  %isText = icmp eq i64 %kind, -1
  br i1 %isText, label %utf, label %done
utf:
  %valid = call i1 @bl_utf8(ptr %data, i64 %len)
  br i1 %valid, label %done, label %unicode
done:
  ret i64 %word
unicode:
  call void @bl_error(ptr %f, ptr %s, i64 5, i64 0)
  unreachable
failure:
  br i1 %owned, label %cleanup, label %ioerr
cleanup:
  call i32 @close(i32 %fd)
  br label %ioerr
ioerr:
  call void @bl_error(ptr %f, ptr %s, i64 7, i64 0)
  unreachable
}
define internal i64 @rt_readText(ptr %f, ptr %s, i64 %file) {
  %fd = call i32 @bl_open(ptr %f, ptr %s, i64 %file, i1 false)
  %text = call i64 @bl_read(ptr %f, ptr %s, i32 %fd, i1 true, i64 -1)
  ret i64 %text
}
define internal i64 @rt_readStdin(ptr %f, ptr %s) {
  %text = call i64 @bl_read(ptr %f, ptr %s, i32 0, i1 false, i64 -1)
  ret i64 %text
}

define internal i1 @bl_send(i32 %fd, i64 %text) {
entry:
  %data = call ptr @bl_data(i64 %text)
  %n = call i64 @bl_len(i64 %text)
  br label %loop
loop:
  %i = phi i64 [0,%entry],[%next,%step]
  %remaining = sub i64 %n, %i
  %empty = icmp eq i64 %remaining, 0
  br i1 %empty, label %done, label %try
try:
  %p = getelementptr i8, ptr %data, i64 %i
  %long = icmp ugt i64 %remaining, 1073741824
  %amount = select i1 %long, i64 1073741824, i64 %remaining
  br label %attempt
attempt:
  %k = call i64 @write(i32 %fd, ptr %p, i64 %amount)
  %ok = icmp sgt i64 %k, 0
  br i1 %ok, label %step, label %retry
retry:
  %negative = icmp slt i64 %k, 0
  %intr = call i1 @bl_interrupted()
  %again = and i1 %negative, %intr
  br i1 %again, label %attempt, label %error
step:
  %next = add i64 %i, %k
  br label %loop
done:
  ret i1 true
error:
  ret i1 false
}
define internal i64 @rt_writeText(ptr %f, ptr %s, i64 %path, i64 %text) {
  %fd = call i32 @bl_open(ptr %f, ptr %s, i64 %path, i1 true)
  %sent = call i1 @bl_send(i32 %fd, i64 %text)
  %rc = call i32 @close(i32 %fd)
  %closed = icmp eq i32 %rc, 0
  %ok = and i1 %sent, %closed
  br i1 %ok, label %done, label %error
error:
  call void @bl_error(ptr %f, ptr %s, i64 8, i64 0)
  unreachable
done:
  ret i64 0
}
define internal i64 @rt_write(ptr %f, ptr %s, i64 %text) {
  %sent = call i1 @bl_send(i32 1, i64 %text)
  br i1 %sent, label %done, label %error
error:
  call void @bl_error(ptr %f, ptr %s, i64 8, i64 0)
  unreachable
done:
  ret i64 0
}
@bl_nl = private constant {i64,i64,i64,i64,[2 x i8]} {i64 -1, i64 1, i64 1, i64 -1, [2 x i8] c"\0A\00"}
define internal i64 @bl_line(ptr %f, ptr %s, i32 %fd, i64 %text) {
  %out = call i64 @bl_concat(i64 %text, i64 ptrtoint (ptr @bl_nl to i64))
  %sent = call i1 @bl_send(i32 %fd, i64 %out)
  call void @bl_drop(i64 %out)
  br i1 %sent, label %done, label %error
error:
  call void @bl_error(ptr %f, ptr %s, i64 8, i64 0)
  unreachable
done:
  ret i64 0
}
define internal i64 @bl_print(ptr %f, ptr %s, i64 %text) {
  %r = call i64 @bl_line(ptr %f, ptr %s, i32 1, i64 %text)
  ret i64 %r
}
define internal i64 @rt_warn(ptr %f, ptr %s, i64 %text) {
  %r = call i64 @bl_line(ptr %f, ptr %s, i32 2, i64 %text)
  ret i64 %r
}

define internal i64 @bl_args(ptr %frame, ptr %site, i32 %argc, ptr %argv) {
entry:
  %argc64 = zext i32 %argc to i64
  %zero = icmp eq i32 %argc, 0
  %sub = sub i64 %argc64, 1
  %count = select i1 %zero, i64 0, i64 %sub
  %list = call i64 @bl_new(i64 1, i64 %count)
  br label %loop
loop:
  %i = phi i64 [0,%entry],[%j,%store]
  %more = icmp ult i64 %i, %count
  br i1 %more, label %read, label %done
read:
  %j = add i64 %i, 1
  %p = getelementptr ptr, ptr %argv, i64 %j
  %data = load ptr, ptr %p
  %n = call i64 @strlen(ptr %data)
  %valid = call i1 @bl_utf8(ptr %data, i64 %n)
  br i1 %valid, label %store, label %error
store:
  %item = call i64 @bl_text(ptr %data, i64 %n)
  call void @bl_put(i64 %list, i64 %i, i64 %item)
  br label %loop
error:
  call void @bl_error(ptr %frame, ptr %site, i64 5, i64 0)
  unreachable
done:
  ret i64 %list
}

; Preserve the distinction between a missing environment entry and an
; explicitly empty one. Never hand an embedded NUL or '=' to getenv.
define internal i64 @rt_envOr(ptr %f, ptr %s, i64 %name, i64 %fallback) {
  %key = call ptr @bl_data(i64 %name)
  %n = call i64 @bl_len(i64 %name)
  %zero = call ptr @memchr(ptr %key, i32 0, i64 %n)
  %eq = call ptr @memchr(ptr %key, i32 61, i64 %n)
  %a = icmp ne ptr %zero, null
  %b = icmp ne ptr %eq, null
  %c = icmp eq i64 %n, 0
  %bad = or i1 %a, %b
  %invalid = or i1 %bad, %c
  br i1 %invalid, label %error, label %lookup
lookup:
  %data = call ptr @getenv(ptr %key)
  %missing = icmp eq ptr %data, null
  br i1 %missing, label %default, label %check
default:
  call void @bl_keep(i64 %fallback)
  ret i64 %fallback
check:
  %size = call i64 @strlen(ptr %data)
  %ok = call i1 @bl_utf8(ptr %data, i64 %size)
  br i1 %ok, label %copy, label %unicode
copy:
  %result = call i64 @bl_text(ptr %data, i64 %size)
  ret i64 %result
unicode:
  call void @bl_error(ptr %f, ptr %s, i64 5, i64 0)
  unreachable
error:
  call void @bl_error(ptr %f, ptr %s, i64 22, i64 0)
  unreachable
}
; A test must reach the runner's assertion and cleanup checks.
@bl_testing = private global i1 false
define internal i64 @rt_exit(ptr %f, ptr %s, i64 %code) noreturn {
  %testing = load i1, ptr @bl_testing
  br i1 %testing, label %blocked, label %worker
worker:
  %threaded = load i1, ptr @bl_threaded
  br i1 %threaded, label %inspect, label %check
inspect:
  %index = load i64, ptr @bl_item_index
  %active = icmp sge i64 %index, 0
  br i1 %active, label %early, label %check
early:
  call void @bl_error(ptr %f, ptr %s, i64 28, i64 0)
  unreachable
blocked:
  call void @bl_error(ptr %f, ptr %s, i64 24, i64 0)
  unreachable
check:
  %ok = icmp ult i64 %code, 256
  br i1 %ok, label %stop, label %error
stop:
  %value = trunc i64 %code to i32
  call void @exit(i32 %value)
  unreachable
error:
  call void @bl_error(ptr %f, ptr %s, i64 23, i64 0)
  unreachable
}
