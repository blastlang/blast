; Operate on actual byte lengths. Embedded NUL must never select a prefix.
declare i32 @closedir(ptr)
declare i32 @mkdir(ptr,i32)
declare i32 @mkstemp(ptr)
declare i32 @rename(ptr,ptr)
declare i32 @unlink(ptr)
declare i32 @fsync(i32)
define internal ptr @bl_path(ptr %f, ptr %s, i64 %path) {
  %p = call ptr @bl_data(i64 %path)
  %n = call i64 @bl_len(i64 %path)
  %zero = call ptr @memchr(ptr %p, i32 0, i64 %n)
  %ok = icmp eq ptr %zero, null
  br i1 %ok, label %done, label %error
done:
  ret ptr %p
error:
  call void @bl_error(ptr %f, ptr %s, i64 7, i64 0)
  unreachable
}
define internal i64 @rt_pathKind(ptr %f, ptr %s, i64 %path) {
  %p = call ptr @bl_path(ptr %f, ptr %s, i64 %path)
  %mode = call i32 @bl_mode_bits(ptr %p)
  %failed = icmp eq i32 %mode, -1
  br i1 %failed, label %missing, label %found
missing:
  %ep = call ptr @bl_errno()
  %e = load i32, ptr %ep
  %absent = icmp eq i32 %e, 2
  %notdir = icmp eq i32 %e, 20
  %unknown = or i1 %absent, %notdir
  br i1 %unknown, label %label, label %error
found:
  %bits = and i32 %mode, 61440
  %type = zext i32 %bits to i64
  br label %label
label:
  %kind = phi i64 [-1,%missing],[%type,%found]
  %name = call i64 @bl_kind(ptr null, ptr null, i64 %kind)
  ret i64 %name
error:
  call void @bl_error(ptr %f, ptr %s, i64 7, i64 0)
  unreachable
}
define internal i64 @rt_canonicalPath(ptr %f, ptr %s, i64 %path) {
  %p = call ptr @bl_path(ptr %f, ptr %s, i64 %path)
  %full = call ptr @bl_resolve(ptr %p)
  %null = icmp eq ptr %full, null
  br i1 %null, label %error, label %check
check:
  %n = call i64 @strlen(ptr %full)
  %valid = call i1 @bl_utf8(ptr %full, i64 %n)
  br i1 %valid, label %done, label %invalid
done:
  %out = call i64 @bl_text(ptr %full, i64 %n)
  call void @free(ptr %full)
  ret i64 %out
invalid:
  call void @free(ptr %full)
  call void @bl_error(ptr %f, ptr %s, i64 5, i64 0)
  unreachable
error:
  call void @bl_error(ptr %f, ptr %s, i64 7, i64 0)
  unreachable
}
define internal i64 @rt_createDir(ptr %f, ptr %s, i64 %path) {
  %p = call ptr @bl_path(ptr %f, ptr %s, i64 %path)
  %status = call i32 @mkdir(ptr %p, i32 448)
  %ok = icmp eq i32 %status, 0
  br i1 %ok, label %done, label %error
done:
  ret i64 0
error:
  call void @bl_error(ptr %f, ptr %s, i64 8, i64 0)
  unreachable
}

; readdir returns a borrowed name. Copy before the next call and clear
; errno first to distinguish end-of-stream from a directory read error.
define internal i64 @rt_listDir(ptr %f, ptr %s, i64 %path) {
entry:
  %p = call ptr @bl_path(ptr %f, ptr %s, i64 %path)
  %dir = call ptr @bl_opendir(ptr %p)
  %null = icmp eq ptr %dir, null
  br i1 %null, label %error, label %init
init:
  %items = alloca i64
  %empty = call i64 @bl_new(i64 1, i64 0)
  store i64 %empty, ptr %items
  %ep = call ptr @bl_errno()
  %offset = load i64, ptr @bl_dir_offset
  br label %loop
loop:
  store i32 0, ptr %ep
  %row = call ptr @bl_readdir(ptr %dir)
  %last = icmp eq ptr %row, null
  br i1 %last, label %end, label %inspect
inspect:
  %name = getelementptr i8, ptr %row, i64 %offset
  %len = call i64 @strlen(ptr %name)
  %c = load i8, ptr %name
  %dot = icmp eq i8 %c, 46
  br i1 %dot, label %hidden, label %validate
hidden:
  %one = icmp eq i64 %len, 1
  %two = icmp eq i64 %len, 2
  %next = getelementptr i8, ptr %name, i64 1
  %second = load i8, ptr %next
  %dot2 = icmp eq i8 %second, 46
  %double = and i1 %two, %dot2
  %skip = or i1 %one, %double
  br i1 %skip, label %loop, label %validate
validate:
  %valid = call i1 @bl_utf8(ptr %name, i64 %len)
  br i1 %valid, label %append, label %invalid
append:
  %text = call i64 @bl_text(ptr %name, i64 %len)
  call i64 @push(ptr %f, ptr %s, ptr %items, i64 %text)
  call void @bl_drop(i64 %text)
  br label %loop
end:
  %errno = load i32, ptr %ep
  %status = call i32 @closedir(ptr %dir)
  %result = or i32 %status, %errno
  %ok = icmp eq i32 %result, 0
  br i1 %ok, label %done, label %error
done:
  %out = load i64, ptr %items
  ret i64 %out
invalid:
  call i32 @closedir(ptr %dir)
  call void @bl_error(ptr %f, ptr %s, i64 5, i64 0)
  unreachable
error:
  call void @bl_error(ptr %f, ptr %s, i64 7, i64 0)
  unreachable
}

; Explicit replacement. A private sibling is fully written and closed
; before becoming visible at the destination name.
@bl_template = private constant [8 x i8] c".XXXXXX\00"
define internal i64 @rt_replaceTextFile(ptr %f, ptr %s, i64 %path, i64 %contents) {
  %p = call ptr @bl_path(ptr %f, ptr %s, i64 %path)
  %n = call i64 @bl_len(i64 %path)
  %len = add i64 %n, 7
  %storage = call i64 @bl_new(i64 -2, i64 %len)
  %name = call ptr @bl_data(i64 %storage)
  call void @llvm.memcpy.p0.p0.i64(ptr %name, ptr %p, i64 %n, i1 false)
  %tail = getelementptr i8, ptr %name, i64 %n
  call void @llvm.memcpy.p0.p0.i64(ptr %tail, ptr @bl_template, i64 8, i1 false)
  %fd = call i32 @mkstemp(ptr %name)
  %valid = icmp sge i32 %fd, 0
  br i1 %valid, label %write, label %error
write:
  %wrote = call i1 @bl_send(i32 %fd, i64 %contents)
  %sync = call i32 @fsync(i32 %fd)
  %closed = call i32 @close(i32 %fd)
  %bad = or i32 %sync, %closed
  %ready = icmp eq i32 %bad, 0
  %ok = and i1 %wrote, %ready
  br i1 %ok, label %publish, label %clean
publish:
  %result = call i32 @rename(ptr %name, ptr %p)
  %sent = icmp eq i32 %result, 0
  br i1 %sent, label %done, label %clean
clean:
  call i32 @unlink(ptr %name)
  br label %error
done:
  call void @bl_drop(i64 %storage)
  ret i64 0
error:
  call void @bl_error(ptr %f, ptr %s, i64 8, i64 0)
  unreachable
}

; Use the platform's digest implementation for source and manifest identity.
@bl_hex = private constant [16 x i8] c"0123456789abcdef"
define internal i64 @rt_sha256(ptr %f, ptr %s, i64 %input) {
entry:
  %scratch = alloca [32 x i8], align 16
  %data = call ptr @bl_data(i64 %input)
  %len = call i64 @bl_len(i64 %input)
  %digest = call ptr @bl_sha256(ptr %data, i64 %len, ptr %scratch)
  %invalid = icmp eq ptr %digest, null
  br i1 %invalid, label %error, label %prepare
prepare:
  %result = call i64 @bl_new(i64 -1, i64 64)
  %out = call ptr @bl_data(i64 %result)
  br label %loop
loop:
  %i = phi i64 [0,%prepare],[%next,%loop]
  %p = getelementptr i8, ptr %scratch, i64 %i
  %byte = load i8, ptr %p
  %unsigned = zext i8 %byte to i64
  %hi = lshr i64 %unsigned, 4
  %lo = and i64 %unsigned, 15
  %first = getelementptr i8, ptr @bl_hex, i64 %hi
  %second = getelementptr i8, ptr @bl_hex, i64 %lo
  %a = load i8, ptr %first
  %b = load i8, ptr %second
  %offset = shl i64 %i, 1
  %x = getelementptr i8, ptr %out, i64 %offset
  %y = getelementptr i8, ptr %x, i64 1
  store i8 %a, ptr %x
  store i8 %b, ptr %y
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, 32
  br i1 %again, label %loop, label %done
done:
  ret i64 %result
error:
  call void @bl_error(ptr %f, ptr %s, i64 21, i64 0)
  unreachable
}
