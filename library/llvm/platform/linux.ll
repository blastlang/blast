; Platform values for CLOCK_MONOTONIC and O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC.
@bl_clock = private constant i32 1
declare i32 @clock_gettime(i32, ptr)
define internal i64 @bl_clock_ns() alwaysinline {
  %ts = alloca [2 x i64], align 8
  %clock = load i32, ptr @bl_clock
  %r = call i32 @clock_gettime(i32 %clock, ptr %ts)
  %ok = icmp eq i32 %r, 0
  br i1 %ok, label %get, label %err
get:
  %sec = load i64, ptr %ts
  %p = getelementptr i64, ptr %ts, i64 1
  %ns = load i64, ptr %p
  %scale = mul i64 %sec, 1000000000
  %total = add i64 %scale, %ns
  ret i64 %total
err:
  ret i64 -1
}

@bl_create = private constant i32 524481
@bl_readonly = private constant i32 524288
declare ptr @__errno_location()
define internal i1 @bl_interrupted() {
  %p = call ptr @__errno_location()
  %e = load i32, ptr %p
  %retry = icmp eq i32 %e, 4
  ret i1 %retry
}

; Linux statx has a fixed structure layout on both supported CPUs.
declare i32 @statx(i32,ptr,i32,i32,ptr)
declare ptr @opendir(ptr)
declare ptr @readdir(ptr)
declare ptr @realpath(ptr,ptr)
declare ptr @SHA256(ptr,i64,ptr)
@bl_dir_offset = private constant i64 19
define internal ptr @bl_errno() {
  %p = call ptr @__errno_location()
  ret ptr %p
}
define internal ptr @bl_resolve(ptr %name) {
  %p = call ptr @realpath(ptr %name, ptr null)
  ret ptr %p
}
define internal i32 @bl_mode_bits(ptr %name) {
  %info = alloca [256 x i8], align 8
  %r = call i32 @statx(i32 -100, ptr %name, i32 256, i32 1, ptr %info)
  %success = icmp eq i32 %r, 0
  br i1 %success, label %ok, label %error
ok:
  %p = getelementptr i8, ptr %info, i64 28
  %mode = load i16, ptr %p
  %flags = zext i16 %mode to i32
  ret i32 %flags
error:
  ret i32 -1
}
define internal ptr @bl_sha256(ptr %in, i64 %length, ptr %out) {
  %r = call ptr @SHA256(ptr %in, i64 %length, ptr %out)
  ret ptr %r
}

define internal ptr @bl_opendir(ptr %name) {
  %p = call ptr @opendir(ptr %name)
  ret ptr %p
}
define internal ptr @bl_readdir(ptr %dir) {
  %p = call ptr @readdir(ptr %dir)
  ret ptr %p
}

declare i32 @get_nprocs()
declare i32 @gettid()
declare i32 @pthread_join(i64, ptr)
define internal i64 @bl_cpus() {
  %count = call i32 @get_nprocs()
  %wide = sext i32 %count to i64
  ret i64 %wide
}
define internal i64 @rt_threadId(ptr %f, ptr %s) {
  %tid = call i32 @gettid()
  %id = zext i32 %tid to i64
  ret i64 %id
}
define internal i32 @bl_join(ptr %handle) {
  %thread = load i64, ptr %handle
  %status = call i32 @pthread_join(i64 %thread, ptr null)
  ret i32 %status
}
