; Platform values for CLOCK_MONOTONIC_RAW and O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC.
@bl_clock = private constant i32 4
declare i64 @clock_gettime_nsec_np(i32)
define internal i64 @bl_clock_ns() alwaysinline {
  %clock = load i32, ptr @bl_clock
  %raw = call i64 @clock_gettime_nsec_np(i32 %clock)
  %bad = icmp eq i64 %raw, 0
  %result = select i1 %bad, i64 -1, i64 %raw
  ret i64 %result
}

@bl_create = private constant i32 16779777
@bl_readonly = private constant i32 16777216
declare ptr @__error()
define internal i1 @bl_interrupted() {
  %p = call ptr @__error()
  %e = load i32, ptr %p
  %retry = icmp eq i32 %e, 4
  ret i1 %retry
}

; Darwin x86_64 also uses the 64-bit inode layout. The x86_64 SDK exports
; explicit INODE64 symbols for the same structure layout.
declare i32 @lstat$INODE64(ptr,ptr)
declare ptr @opendir$INODE64(ptr)
declare ptr @readdir$INODE64(ptr)
declare ptr @realpath$DARWIN_EXTSN(ptr,ptr)
declare ptr @CC_SHA256(ptr,i32,ptr)
@bl_dir_offset = private constant i64 21
define internal ptr @bl_errno() {
  %p = call ptr @__error()
  ret ptr %p
}
define internal ptr @bl_resolve(ptr %name) {
  %p = call ptr @realpath$DARWIN_EXTSN(ptr %name, ptr null)
  ret ptr %p
}
define internal i32 @bl_mode_bits(ptr %name) {
  %info = alloca [144 x i8], align 8
  %r = call i32 @lstat$INODE64(ptr %name, ptr %info)
  %success = icmp eq i32 %r, 0
  br i1 %success, label %ok, label %error
ok:
  %p = getelementptr i8, ptr %info, i64 4
  %mode = load i16, ptr %p
  %flags = zext i16 %mode to i32
  ret i32 %flags
error:
  ret i32 -1
}
define internal ptr @bl_sha256(ptr %in, i64 %length, ptr %out) {
  %ok = icmp ule i64 %length, 4294967295
  br i1 %ok, label %hash, label %error
hash:
  %n = trunc i64 %length to i32
  %r = call ptr @CC_SHA256(ptr %in, i32 %n, ptr %out)
  ret ptr %r
error:
  ret ptr null
}

define internal ptr @bl_opendir(ptr %name) {
  %p = call ptr @opendir$INODE64(ptr %name)
  ret ptr %p
}
define internal ptr @bl_readdir(ptr %dir) {
  %p = call ptr @readdir$INODE64(ptr %dir)
  ret ptr %p
}

declare i64 @sysconf(i32)
declare i32 @pthread_threadid_np(ptr, ptr)
declare i32 @pthread_join(ptr, ptr)
define internal i64 @bl_cpus() {
  %count = call i64 @sysconf(i32 58)
  ret i64 %count
}
define internal i64 @rt_threadId(ptr %f, ptr %s) {
  %slot = alloca i64
  %status = call i32 @pthread_threadid_np(ptr null, ptr %slot)
  %valid = icmp eq i32 %status, 0
  br i1 %valid, label %done, label %error
done:
  %id = load i64, ptr %slot
  ret i64 %id
error:
  call void @bl_error(ptr %f, ptr %s, i64 25, i64 0)
  unreachable
}
define internal i32 @bl_join(ptr %handle) {
  %thread = load ptr, ptr %handle
  %status = call i32 @pthread_join(ptr %thread, ptr null)
  ret i32 %status
}
