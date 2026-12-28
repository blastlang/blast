; Frame = { caller, call site in caller, Blast name, depth }
; Site = { file, line, column }. These are the Blast locations, even when
; LLVM inlines a function. Only failures walk the chain and format text.
%Frame = type { ptr, ptr, i64, i64 }
%Site = type { i64, i64, i64 }
@bl_mode = private constant [18 x i8] c"BLAST_DIAGNOSTICS\00"
@bl_json_mode = private constant [5 x i8] c"json\00"
@bl_empty = private constant [5 x i64] [i64 -1, i64 0, i64 0, i64 -1, i64 0]

define internal void @bl_enter(ptr %frame, ptr %caller, ptr %site, i64 %name) alwaysinline {
  %top = icmp eq ptr %caller, null
  br i1 %top, label %init, label %parent
parent:
  %p = getelementptr %Frame, ptr %caller, i32 0, i32 3
  %prev = load i64, ptr %p
  %d = add i64 %prev, 1
  br label %init
init:
  %depth = phi i64 [0,%0],[%d,%parent]
  store ptr %caller, ptr %frame
  %pos = getelementptr %Frame, ptr %frame, i32 0, i32 1
  store ptr %site, ptr %pos
  %func = getelementptr %Frame, ptr %frame, i32 0, i32 2
  store i64 %name, ptr %func
  %count = getelementptr %Frame, ptr %frame, i32 0, i32 3
  store i64 %depth, ptr %count
  %excessive = icmp ugt i64 %depth, 256
  br i1 %excessive, label %error, label %done
error:
  call void @bl_error(ptr %frame, ptr %site, i64 11, i64 0)
  unreachable
done:
  ret void
}

@bl_failed = private global i8 0
declare i32 @sched_yield()
define internal i64 @bl_failure_index() cold {
  %threaded = load i1, ptr @bl_threaded
  br i1 %threaded, label %claim, label %local
local:
  ret i64 -1
claim:
  %prior = atomicrmw xchg ptr @bl_failed, i8 1 acq_rel
  %first = icmp eq i8 %prior, 0
  br i1 %first, label %owner, label %wait
owner:
  %index = load i64, ptr @bl_item_index
  ret i64 %index
wait:
  call i32 @sched_yield()
  br label %wait
}

define internal void @bl_error(ptr %frame, ptr %site, i64 %kind, i64 %detail) cold noreturn {
  %itemIndex = call i64 @bl_failure_index()
  %config = call ptr @getenv(ptr @bl_mode)
  %absent = icmp eq ptr %config, null
  br i1 %absent, label %begin, label %check
check:
  %cmp = call i32 @strcmp(ptr %config, ptr @bl_json_mode)
  %isjson = icmp eq i32 %cmp, 0
  %json = zext i1 %isjson to i64
  br label %begin
begin:
  %mode = phi i64 [0,%0],[%json,%check]
  %source = load i64, ptr @bl_source
  %filename = load i64, ptr %site
  %none = icmp eq i64 %detail, 0
  %msg = select i1 %none, i64 ptrtoint (ptr @bl_empty to i64), i64 %detail
  %header = call i64 @bl_header_text(ptr null, ptr null, i64 %mode, i64 %source, i64 %filename, i64 %kind, i64 %msg, i64 %itemIndex)
  %sink = alloca i64
  store i64 %header, ptr %sink
  br label %loop
loop:
  %f = phi ptr [%frame,%begin],[%parent,%row]
  %s = phi ptr [%site,%begin],[%previous,%row]
  %last = icmp eq ptr %f, null
  br i1 %last, label %end, label %row
row:
  %first = icmp eq ptr %f, %frame
  %initial = zext i1 %first to i64
  %nameAt = getelementptr %Frame, ptr %f, i32 0, i32 2
  %name = load i64, ptr %nameAt
  %file = load i64, ptr %s
  %ln = getelementptr %Site, ptr %s, i32 0, i32 1
  %line = load i64, ptr %ln
  %col = getelementptr %Site, ptr %s, i32 0, i32 2
  %column = load i64, ptr %col
  %item = call i64 @bl_frame_text(ptr null, ptr null, i64 %mode, i64 %initial, i64 %name, i64 %file, i64 %line, i64 %column)
  call void @bl_append(ptr %sink, i64 %item)
  call void @bl_drop(i64 %item)
  %at = getelementptr %Frame, ptr %f, i32 0, i32 1
  %previous = load ptr, ptr %at
  %parent = load ptr, ptr %f
  br label %loop
end:
  %footer = call i64 @bl_footer_text(ptr null, ptr null, i64 %mode, i64 %source)
  call void @bl_append(ptr %sink, i64 %footer)
  %out = load i64, ptr %sink
  call i1 @bl_send(i32 2, i64 %out)
  call void @exit(i32 1)
  unreachable
}

define internal i64 @rt_fail(ptr %f, ptr %s, i64 %msg) cold noreturn {
  call void @bl_error(ptr %f, ptr %s, i64 9, i64 %msg)
  unreachable
}
define internal i64 @bl_count(ptr %f, ptr %s, i64 %x) {
  %neg = icmp slt i64 %x, 0
  br i1 %neg, label %err, label %ok
err:
  call void @bl_error(ptr %f, ptr %s, i64 10, i64 0)
  unreachable
ok:
  ret i64 %x
}
define internal i64 @rt_clamp(ptr %f, ptr %s, i64 %x, i64 %lo, i64 %hi) {
  %bad = icmp slt i64 %hi, %lo
  br i1 %bad, label %err, label %ok
err:
  call void @bl_error(ptr %f, ptr %s, i64 12, i64 0)
  unreachable
ok:
  %below = icmp slt i64 %x, %lo
  %above = icmp sgt i64 %x, %hi
  %lower = select i1 %below, i64 %lo, i64 %x
  %out = select i1 %above, i64 %hi, i64 %lower
  ret i64 %out
}
define internal i64 @rt_abs(ptr %f, ptr %s, i64 %x) {
  %neg = icmp slt i64 %x, 0
  br i1 %neg, label %convert, label %done
convert:
  %v = call i64 @bl_sub(ptr %f, ptr %s, i64 0, i64 %x)
  ret i64 %v
done:
  ret i64 %x
}
define internal i64 @bl_rem(ptr %f, ptr %s, i64 %x, i64 %y) {
  %zero = icmp eq i64 %y, 0
  br i1 %zero, label %err, label %divide
err:
  call void @bl_error(ptr %f, ptr %s, i64 3, i64 0)
  unreachable
divide:
  %special = icmp eq i64 %y, -1
  %divisor = select i1 %special, i64 1, i64 %y
  %result = srem i64 %x, %divisor
  ret i64 %result
}

define internal i64 @bl_add(ptr %f, ptr %s, i64 %x, i64 %y) alwaysinline {
  %pair = call {i64,i1} @llvm.sadd.with.overflow.i64(i64 %x,i64 %y)
  %overflow = extractvalue {i64,i1} %pair, 1
  br i1 %overflow, label %err, label %ok
err:
  call void @bl_error(ptr %f, ptr %s, i64 2, i64 0)
  unreachable
ok:
  %value = extractvalue {i64,i1} %pair, 0
  ret i64 %value
}

define internal i64 @bl_sub(ptr %f, ptr %s, i64 %x, i64 %y) alwaysinline {
  %pair = call {i64,i1} @llvm.ssub.with.overflow.i64(i64 %x,i64 %y)
  %overflow = extractvalue {i64,i1} %pair, 1
  br i1 %overflow, label %err, label %ok
err:
  call void @bl_error(ptr %f, ptr %s, i64 2, i64 0)
  unreachable
ok:
  %value = extractvalue {i64,i1} %pair, 0
  ret i64 %value
}

define internal i64 @bl_mul(ptr %f, ptr %s, i64 %x, i64 %y) alwaysinline {
  %pair = call {i64,i1} @llvm.smul.with.overflow.i64(i64 %x,i64 %y)
  %overflow = extractvalue {i64,i1} %pair, 1
  br i1 %overflow, label %err, label %ok
err:
  call void @bl_error(ptr %f, ptr %s, i64 2, i64 0)
  unreachable
ok:
  %value = extractvalue {i64,i1} %pair, 0
  ret i64 %value
}
