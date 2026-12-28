; Blast 64-bit native ABI. The first four words of managed storage are
; owners, length, capacity, layout. Negative owner count means immortal.
; Layout -1 is UTF-8, -2 is binary, 0 is raw words, 1 is owned words, and
; a larger value addresses one ownership byte per checked record field.
; The type checker disallows cycles. Ownership is deterministic.
declare noalias ptr @malloc(i64)
declare ptr @realloc(ptr, i64)
declare void @free(ptr)
declare void @exit(i32) noreturn
declare i32 @memcmp(ptr, ptr, i64)
declare ptr @memchr(ptr, i32, i64)
declare ptr @memmem(ptr, i64, ptr, i64)
declare i64 @strlen(ptr)
declare ptr @getenv(ptr)
declare i32 @strcmp(ptr, ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare {i64,i1} @llvm.sadd.with.overflow.i64(i64,i64)
declare {i64,i1} @llvm.ssub.with.overflow.i64(i64,i64)
declare {i64,i1} @llvm.smul.with.overflow.i64(i64,i64)

@bl_live = internal global i64 0, align 8
@bl_allocations = internal global i64 0, align 8
@bl_copies = internal global i64 0, align 8
define internal i64 @rt_heapAllocs(ptr %f,ptr %s) {
  %n = load atomic i64, ptr @bl_allocations monotonic, align 8
  ret i64 %n
}
define internal i64 @rt_bufferCopies(ptr %f,ptr %s) {
  %n = load atomic i64, ptr @bl_copies monotonic, align 8
  ret i64 %n
}
define internal i64 @rt_liveObjects(ptr %f,ptr %s) {
  %n = load atomic i64, ptr @bl_live monotonic, align 8
  ret i64 %n
}
define internal i64 @rt_blackBox(ptr %f,ptr %s,i64 %n) {
  %out = call i64 asm sideeffect "", "=r,0,~{memory}"(i64 %n)
  ret i64 %out
}
define internal void @bl_increment(ptr %counter) alwaysinline {
  %on = load i1, ptr @bl_audit
  br i1 %on, label %count, label %done
count:
  %prev = atomicrmw add ptr %counter, i64 1 monotonic, align 8
  br label %done
done:
  ret void
}
@bl_oom = private constant [26 x i8] c"BLAST_MEMORY allocation\0A\00\00"
@bl_leak = private constant [27 x i8] c"BLAST_MEMORY live objects\0A\00"
define internal void @bl_nomem() cold noreturn {
  call i64 @write(i32 2, ptr @bl_oom, i64 24)
  call void @exit(i32 70)
  unreachable
}
define internal void @bl_track(i64 %change) alwaysinline {
  %audit = load i1, ptr @bl_audit
  br i1 %audit, label %count, label %done
count:
  %prev = atomicrmw add ptr @bl_live, i64 %change monotonic, align 8
  br label %done
done:
  ret void
}
define internal i32 @bl_finish() {
  %audit = load i1, ptr @bl_audit
  %live = load atomic i64, ptr @bl_live monotonic, align 8
  %leaked = icmp ne i64 %live, 0
  %bad = and i1 %audit, %leaked
  br i1 %bad, label %error, label %ok
error:
  call i64 @write(i32 2, ptr @bl_leak, i64 26)
  ret i32 70
ok:
  ret i32 0
}
define internal ptr @bl_data(i64 %word) alwaysinline {
  %base = inttoptr i64 %word to ptr
  %p = getelementptr i64, ptr %base, i64 4
  ret ptr %p
}
define internal ptr @bl_slot(i64 %word, i64 %i) alwaysinline {
  %data = call ptr @bl_data(i64 %word)
  %p = getelementptr i64, ptr %data, i64 %i
  ret ptr %p
}
define internal i64 @bl_get(i64 %word, i64 %i) alwaysinline {
  %p = call ptr @bl_slot(i64 %word, i64 %i)
  %v = load i64, ptr %p
  ret i64 %v
}
define internal void @bl_put(i64 %word, i64 %i, i64 %v) alwaysinline {
  %p = call ptr @bl_slot(i64 %word, i64 %i)
  store i64 %v, ptr %p
  ret void
}
define internal i64 @bl_header(i64 %word, i64 %i) alwaysinline {
  %base = inttoptr i64 %word to ptr
  %p = getelementptr i64, ptr %base, i64 %i
  %v = load i64, ptr %p
  ret i64 %v
}
define internal i64 @bl_len(i64 %word) alwaysinline {
  %v = call i64 @bl_header(i64 %word, i64 1)
  ret i64 %v
}
define internal void @bl_size(i64 %word, i64 %n) alwaysinline {
  %base = inttoptr i64 %word to ptr
  %p = getelementptr i64, ptr %base, i64 1
  store i64 %n, ptr %p
  ret void
}
define internal i64 @bl_bytes(i64 %kind, i64 %len) alwaysinline {
  %bytes = icmp slt i64 %kind, 0
  %words = shl i64 %len, 3
  %count = select i1 %bytes, i64 %len, i64 %words
  ret i64 %count
}
define internal i64 @bl_space(i64 %kind, i64 %len) alwaysinline {
  %large = icmp ugt i64 %len, 1152921504606846960
  br i1 %large, label %failure, label %ok
failure:
  call void @bl_nomem()
  unreachable
ok:
  %size = call i64 @bl_bytes(i64 %kind, i64 %len)
  %total = add i64 %size, 33
  ret i64 %total
}
define internal i64 @bl_new(i64 %kind, i64 %len) {
  %n = call i64 @bl_space(i64 %kind, i64 %len)
  %base = call ptr @malloc(i64 %n)
  %bad = icmp eq ptr %base, null
  br i1 %bad, label %failure, label %ok
failure:
  call void @bl_nomem()
  unreachable
ok:
  call void @bl_track(i64 1)
  call void @bl_increment(ptr @bl_allocations)
  %word = ptrtoint ptr %base to i64
  store i64 1, ptr %base
  call void @bl_size(i64 %word, i64 %len)
  %cap = getelementptr i64, ptr %base, i64 2
  store i64 %len, ptr %cap
  %layout = getelementptr i64, ptr %base, i64 3
  store i64 %kind, ptr %layout
  %end = getelementptr i8, ptr %base, i64 %n
  %last = getelementptr i8, ptr %end, i64 -1
  store i8 0, ptr %last
  ret i64 %word
}
define internal i1 @bl_ref(i64 %kind, i64 %index) alwaysinline {
  %isStruct = icmp sgt i64 %kind, 1
  br i1 %isStruct, label %field, label %list
field:
  %desc = inttoptr i64 %kind to ptr
  %pos = getelementptr i8, ptr %desc, i64 %index
  %owns = load i8, ptr %pos
  %result = icmp ne i8 %owns, 0
  ret i1 %result
list:
  %refs = icmp eq i64 %kind, 1
  ret i1 %refs
}
define internal i64 @bl_owners(i64 %word) alwaysinline {
  %p = inttoptr i64 %word to ptr
  %parallel = load i1, ptr @bl_threaded
  br i1 %parallel, label %atomic, label %local
atomic:
  %nr = load atomic i64, ptr %p acquire, align 8
  ret i64 %nr
local:
  %n = load i64, ptr %p
  ret i64 %n
}
define internal void @bl_keep(i64 %word) alwaysinline {
  %null = icmp eq i64 %word, 0
  br i1 %null, label %done, label %live
live:
  %base = inttoptr i64 %word to ptr
  %refs = call i64 @bl_owners(i64 %word)
  %constant = icmp slt i64 %refs, 0
  br i1 %constant, label %done, label %inc
inc:
  %parallel = load i1, ptr @bl_threaded
  br i1 %parallel, label %atomic, label %local
atomic:
  %before = atomicrmw add ptr %base, i64 1 monotonic, align 8
  br label %done
local:
  %next = add i64 %refs, 1
  store i64 %next, ptr %base
  br label %done
done:
  ret void
}
define internal void @bl_children(i64 %word, i1 %retain) {
  %kind = call i64 @bl_header(i64 %word, i64 3)
  %refs = icmp sgt i64 %kind, 0
  %len = call i64 @bl_len(i64 %word)
  br i1 %refs, label %head, label %done
head:
  %i = phi i64 [0,%0],[%next,%step]
  %more = icmp ult i64 %i, %len
  br i1 %more, label %check, label %done
check:
  %isref = call i1 @bl_ref(i64 %kind, i64 %i)
  br i1 %isref, label %act, label %step
act:
  %child = call i64 @bl_get(i64 %word, i64 %i)
  br i1 %retain, label %keep, label %drop
keep:
  call void @bl_keep(i64 %child)
  br label %step
drop:
  call void @bl_drop(i64 %child)
  br label %step
step:
  %next = add i64 %i, 1
  br label %head
done:
  ret void
}
define internal void @bl_drop(i64 %word) {
  %null = icmp eq i64 %word, 0
  br i1 %null, label %done, label %live
live:
  %base = inttoptr i64 %word to ptr
  %refs = call i64 @bl_owners(i64 %word)
  %constant = icmp slt i64 %refs, 0
  br i1 %constant, label %done, label %dec
dec:
  %parallel = load i1, ptr @bl_threaded
  br i1 %parallel, label %atomic, label %local
atomic:
  %before = atomicrmw sub ptr %base, i64 1 acq_rel, align 8
  br label %check
local:
  %next = sub i64 %refs, 1
  store i64 %next, ptr %base
  br label %check
check:
  %old = phi i64 [%refs,%local],[%before,%atomic]
  %last = icmp eq i64 %old, 1
  br i1 %last, label %destroy, label %done
destroy:
  call void @bl_children(i64 %word, i1 false)
  call void @bl_track(i64 -1)
  call void @free(ptr %base)
  br label %done
done:
  ret void
}

; Take a mutable slot. A shared value is copied once, before the first
; write. Growing an exclusive buffer need not touch child ownership.
@bl_capacity_error = private constant [22 x i8] c"BLAST_MEMORY capacity\0A"
define internal i64 @bl_reserve(ptr %slot, i64 %extra) alwaysinline {
entry:
  %word = call i64 @bl_storage(ptr %slot, i64 %extra)
  %audit = load i1, ptr @bl_audit
  br i1 %audit, label %check, label %done
check:
  %n = call i64 @bl_len(i64 %word)
  %cap = call i64 @bl_header(i64 %word, i64 2)
  %lengthOK = icmp ule i64 %n, %cap
  %spare = sub i64 %cap, %n
  %fits = icmp ule i64 %extra, %spare
  %valid = and i1 %lengthOK, %fits
  br i1 %valid, label %done, label %error
error:
  call i64 @write(i32 2, ptr @bl_capacity_error, i64 22)
  call void @exit(i32 70)
  unreachable
done:
  ret i64 %word
}
define internal i64 @bl_storage(ptr %slot, i64 %extra) {
  %old = load i64, ptr %slot
  %n = call i64 @bl_len(i64 %old)
  %cap = call i64 @bl_header(i64 %old, i64 2)
  %kind = call i64 @bl_header(i64 %old, i64 3)
  %refs = call i64 @bl_owners(i64 %old)
  %need = add i64 %n, %extra
  %grow = icmp ugt i64 %need, %cap
  %unique = icmp eq i64 %refs, 1
  %twice = shl i64 %cap, 1
  %bigger = add i64 %twice, 8
  %enough = icmp uge i64 %bigger, %need
  %max = select i1 %enough, i64 %bigger, i64 %need
  br i1 %unique, label %direct, label %clone
direct:
  br i1 %grow, label %extend, label %done
done:
  ret i64 %old
extend:
  %size = call i64 @bl_space(i64 %kind, i64 %max)
  %base = inttoptr i64 %old to ptr
  call void @bl_increment(ptr @bl_allocations)
  %new = call ptr @realloc(ptr %base, i64 %size)
  %bad = icmp eq ptr %new, null
  br i1 %bad, label %failure, label %ok
failure:
  call void @bl_nomem()
  unreachable
ok:
  %p = getelementptr i64, ptr %new, i64 2
  store i64 %max, ptr %p
  %word = ptrtoint ptr %new to i64
  store i64 %word, ptr %slot
  ret i64 %word
clone:
  call void @bl_increment(ptr @bl_copies)
  %capacity = select i1 %grow, i64 %max, i64 %need
  %copy = call i64 @bl_new(i64 %kind, i64 %capacity)
  call void @bl_size(i64 %copy, i64 %n)
  %to = call ptr @bl_data(i64 %copy)
  %from = call ptr @bl_data(i64 %old)
  %len = call i64 @bl_bytes(i64 %kind, i64 %n)
  call void @llvm.memcpy.p0.p0.i64(ptr %to, ptr %from, i64 %len, i1 false)
  %end = getelementptr i8, ptr %to, i64 %len
  store i8 0, ptr %end
  call void @bl_children(i64 %copy, i1 true)
  store i64 %copy, ptr %slot
  call void @bl_drop(i64 %old)
  ret i64 %copy
}
define internal ptr @bl_field(ptr %slot, i64 %i) {
  %r = call i64 @bl_reserve(ptr %slot, i64 0)
  %p = call ptr @bl_slot(i64 %r, i64 %i)
  ret ptr %p
}
define internal i64 @bl_at(ptr %frame, ptr %site, i64 %list, i64 %i) {
  %n = call i64 @bl_len(i64 %list)
  %valid = icmp ult i64 %i, %n
  br i1 %valid, label %ok, label %error
error:
  call void @bl_error(ptr %frame, ptr %site, i64 1, i64 0)
  unreachable
ok:
  %v = call i64 @bl_get(i64 %list, i64 %i)
  ret i64 %v
}
define internal i64 @push(ptr %frame, ptr %site, ptr %slot, i64 %item) {
  %word = call i64 @bl_reserve(ptr %slot, i64 1)
  %n = call i64 @bl_len(i64 %word)
  %kind = call i64 @bl_header(i64 %word, i64 3)
  %ref = icmp eq i64 %kind, 1
  br i1 %ref, label %keep, label %add
keep:
  call void @bl_keep(i64 %item)
  br label %add
add:
  call void @bl_put(i64 %word, i64 %n, i64 %item)
  %next = add i64 %n, 1
  call void @bl_size(i64 %word, i64 %next)
  ret i64 0
}
define internal i64 @setAt(ptr %frame, ptr %site, ptr %slot, i64 %i, i64 %item) {
  %word = call i64 @bl_reserve(ptr %slot, i64 0)
  %prior = call i64 @bl_at(ptr %frame, ptr %site, i64 %word, i64 %i)
  %kind = call i64 @bl_header(i64 %word, i64 3)
  %ref = icmp eq i64 %kind, 1
  br i1 %ref, label %keep, label %set
keep:
  call void @bl_keep(i64 %item)
  call void @bl_drop(i64 %prior)
  br label %set
set:
  call void @bl_put(i64 %word, i64 %i, i64 %item)
  ret i64 0
}
define internal i64 @dropLast(ptr %frame, ptr %site, ptr %slot) {
  %word = call i64 @bl_reserve(ptr %slot, i64 0)
  %n = call i64 @bl_len(i64 %word)
  %i = sub i64 %n, 1
  %prior = call i64 @bl_at(ptr %frame, ptr %site, i64 %word, i64 %i)
  call void @bl_size(i64 %word, i64 %i)
  %kind = call i64 @bl_header(i64 %word, i64 3)
  %ref = icmp eq i64 %kind, 1
  br i1 %ref, label %release, label %done
release:
  call void @bl_drop(i64 %prior)
  br label %done
done:
  ret i64 0
}
define internal i64 @bl_equal(i64 %a, i64 %b) {
  %same = icmp eq i64 %a, %b
  br i1 %same, label %yes, label %nullable
nullable:
  %n1 = icmp eq i64 %a, 0
  %n2 = icmp eq i64 %b, 0
  %absent = or i1 %n1, %n2
  br i1 %absent, label %no, label %sizes
sizes:
  %n = call i64 @bl_len(i64 %a)
  %m = call i64 @bl_len(i64 %b)
  %match = icmp eq i64 %n, %m
  br i1 %match, label %type, label %no
type:
  %kind = call i64 @bl_header(i64 %a, i64 3)
  %plain = icmp sle i64 %kind, 0
  br i1 %plain, label %bytes, label %loop
bytes:
  %size = call i64 @bl_bytes(i64 %kind, i64 %n)
  %x = call ptr @bl_data(i64 %a)
  %y = call ptr @bl_data(i64 %b)
  %cmp = call i32 @memcmp(ptr %x, ptr %y, i64 %size)
  %eq = icmp eq i32 %cmp, 0
  %res = zext i1 %eq to i64
  ret i64 %res
loop:
  %i = phi i64 [0,%type],[%next,%step]
  %more = icmp ult i64 %i, %n
  br i1 %more, label %check, label %yes
check:
  %left = call i64 @bl_get(i64 %a, i64 %i)
  %right = call i64 @bl_get(i64 %b, i64 %i)
  %identical = icmp eq i64 %left, %right
  br i1 %identical, label %step, label %field
field:
  %ref = call i1 @bl_ref(i64 %kind, i64 %i)
  br i1 %ref, label %compare, label %no
compare:
  %nested = call i64 @bl_equal(i64 %left, i64 %right)
  %alike = icmp ne i64 %nested, 0
  br i1 %alike, label %step, label %no
step:
  %next = add i64 %i, 1
  br label %loop
yes:
  ret i64 1
no:
  ret i64 0
}
