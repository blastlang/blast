%Work = type { ptr, ptr, ptr, ptr, ptr, i64, i64 }
@bl_item_index = internal thread_local global i64 -1
declare i32 @pthread_create(ptr, ptr, ptr, ptr)

define internal ptr @bl_worker(ptr %arg) {
entry:
  %prior = load i64, ptr @bl_item_index
  %job = load %Work, ptr %arg
  %parent = extractvalue %Work %job, 0
  %site = extractvalue %Work %job, 1
  %callback = extractvalue %Work %job, 2
  %captures = extractvalue %Work %job, 3
  %data = extractvalue %Work %job, 4
  %start = extractvalue %Work %job, 5
  %stop = extractvalue %Work %job, 6
  br label %loop
loop:
  %i = phi i64 [%start,%entry], [%next,%body]
  %has = icmp ult i64 %i, %stop
  br i1 %has, label %body, label %done
body:
  store i64 %i, ptr @bl_item_index
  %item = getelementptr i64, ptr %data, i64 %i
  call void %callback(ptr %parent, ptr %site, ptr %captures, ptr %item, i64 %i)
  %next = add i64 %i, 1
  br label %loop
done:
  store i64 %prior, ptr @bl_item_index
  ret ptr null
}

define internal void @bl_parallel(ptr %f, ptr %s, ptr %body, ptr %captures, i64 %data) {
entry:
  %size = call i64 @bl_len(i64 %data)
  %items = call ptr @bl_data(i64 %data)
  call void @bl_dispatch(ptr %f, ptr %s, ptr %body, ptr %captures, ptr %items, i64 %size)
  ret void
}

define internal void @bl_dispatch(ptr %f, ptr %s, ptr %body, ptr %captures, ptr %data, i64 %size) {
entry:
  %empty = icmp eq i64 %size, 0
  br i1 %empty, label %done, label %start
start:
  %a = insertvalue %Work poison, ptr %f, 0
  %b = insertvalue %Work %a, ptr %s, 1
  %c = insertvalue %Work %b, ptr %body, 2
  %d = insertvalue %Work %c, ptr %captures, 3
  %shared = insertvalue %Work %d, ptr %data, 4
  %current = load i64, ptr @bl_item_index
  %nested = icmp sge i64 %current, 0
  br i1 %nested, label %single, label %configure
configure:
  %available = call i64 @bl_cpus()
  %count = call i64 @bl_worker_count(ptr %f, ptr %s, i64 %available, i64 %size)
  %invalid = icmp eq i64 %count, 0
  br i1 %invalid, label %configError, label %choose
choose:
  %solo = icmp eq i64 %count, 1
  br i1 %solo, label %single, label %many
single:
  %one = alloca %Work
  %initial = insertvalue %Work %shared, i64 0, 5
  %full = insertvalue %Work %initial, i64 %size, 6
  store %Work %full, ptr %one
  call ptr @bl_worker(ptr %one)
  br label %done
many:
  %partition = udiv i64 %size, %count
  %remaining = urem i64 %size, %count
  %jobs = alloca %Work, i64 %count
  %threads = alloca ptr, i64 %count
  br label %split
split:
  %i = phi i64 [0,%many], [%next,%advance]
  %first = phi i64 [0,%many], [%limit,%advance]
  %larger = icmp ult i64 %i, %remaining
  %extra = zext i1 %larger to i64
  %items = add i64 %partition, %extra
  %limit = add i64 %first, %items
  %lo = insertvalue %Work %shared, i64 %first, 5
  %part = insertvalue %Work %lo, i64 %limit, 6
  %job = getelementptr %Work, ptr %jobs, i64 %i
  store %Work %part, ptr %job
  %main = icmp eq i64 %i, 0
  br i1 %main, label %advance, label %launch
launch:
  %handle = getelementptr ptr, ptr %threads, i64 %i
  %rc = call i32 @pthread_create(ptr %handle, ptr null, ptr @bl_worker, ptr %job)
  %ok = icmp eq i32 %rc, 0
  br i1 %ok, label %advance, label %cleanup
advance:
  %next = add i64 %i, 1
  %all = icmp eq i64 %next, %count
  br i1 %all, label %local, label %split
local:
  call ptr @bl_worker(ptr %jobs)
  br label %cleanup
cleanup:
  %failed = phi i1 [true,%launch], [false,%local]
  %launched = phi i64 [%i,%launch], [%count,%local]
  br label %join
join:
  %index = phi i64 [1,%cleanup], [%more,%wait]
  %finished = icmp eq i64 %index, %launched
  br i1 %finished, label %collected, label %wait
wait:
  %handlePtr = getelementptr ptr, ptr %threads, i64 %index
  %joined = call i32 @bl_join(ptr %handlePtr)
  %success = icmp eq i32 %joined, 0
  %more = add i64 %index, 1
  br i1 %success, label %join, label %threadError
collected:
  br i1 %failed, label %threadError, label %done
threadError:
  call void @bl_error(ptr %f, ptr %s, i64 25, i64 0)
  unreachable
configError:
  call void @bl_error(ptr %f, ptr %s, i64 26, i64 0)
  unreachable
done:
  ret void
}
