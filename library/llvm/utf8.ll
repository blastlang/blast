; Validate a bounded span. Skip a whole ASCII block with two unaligned
; vector loads. For mixed input, check the continuation pattern and the
; four special second-byte ranges for 16 bytes simultaneously. Revisit an
; unfinished sequence at a block boundary. The final tail is scalar.
declare i8 @llvm.vector.reduce.or.v16i8(<16 x i8>)
define internal i1 @bl_utf8(ptr %bytes, i64 %length) {
  br label %loop
loop:
  %i = phi i64 [0,%0],[%skip,%fast],[%advance,%vectorOK],[%next,%ascii],[%after,%complete]
  %data = getelementptr i8, ptr %bytes, i64 %i
  %left = sub i64 %length, %i
  %wide = icmp uge i64 %left, 32
  br i1 %wide, label %block, label %tail
block:
  %second = getelementptr i8, ptr %data, i64 16
  %a = load <2 x i64>, ptr %data, align 1
  %b = load <2 x i64>, ptr %second, align 1
  %both = or <2 x i64> %a, %b
  %lo = extractelement <2 x i64> %both, i32 0
  %hi = extractelement <2 x i64> %both, i32 1
  %combined = or i64 %lo, %hi
  %high = and i64 %combined, -9187201950435737472
  %simple = icmp eq i64 %high, 0
  br i1 %simple, label %fast, label %vector
vector:
  %v = bitcast <2 x i64> %a to <16 x i8>
  %v1 = shufflevector <16 x i8> zeroinitializer, <16 x i8> %v, <16 x i32> <i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29, i32 30>
  %v2 = shufflevector <16 x i8> zeroinitializer, <16 x i8> %v, <16 x i32> <i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28, i32 29>
  %v3 = shufflevector <16 x i8> zeroinitializer, <16 x i8> %v, <16 x i32> <i32 13, i32 14, i32 15, i32 16, i32 17, i32 18, i32 19, i32 20, i32 21, i32 22, i32 23, i32 24, i32 25, i32 26, i32 27, i32 28>
  %lead1 = icmp uge <16 x i8> %v1, splat (i8 192)
  %lead2 = icmp uge <16 x i8> %v2, splat (i8 224)
  %lead3 = icmp uge <16 x i8> %v3, splat (i8 240)
  %need12 = or <16 x i1> %lead1, %lead2
  %need = or <16 x i1> %need12, %lead3
  %bits = and <16 x i8> %v, splat (i8 192)
  %cont = icmp eq <16 x i8> %bits, splat (i8 128)
  %wrong = xor <16 x i1> %need, %cont
  %ve0 = icmp eq <16 x i8> %v1, splat (i8 224)
  %ved = icmp eq <16 x i8> %v1, splat (i8 237)
  %vf0 = icmp eq <16 x i8> %v1, splat (i8 240)
  %vf4 = icmp eq <16 x i8> %v1, splat (i8 244)
  %vt0 = icmp ult <16 x i8> %v, splat (i8 160)
  %vt1 = icmp uge <16 x i8> %v, splat (i8 160)
  %vt2 = icmp ult <16 x i8> %v, splat (i8 144)
  %vt3 = icmp uge <16 x i8> %v, splat (i8 144)
  %over3 = and <16 x i1> %ve0, %vt0
  %surrogate = and <16 x i1> %ved, %vt1
  %over4 = and <16 x i1> %vf0, %vt2
  %large = and <16 x i1> %vf4, %vt3
  %tooHigh = icmp ugt <16 x i8> %v, splat (i8 244)
  %shift = sub <16 x i8> %v, splat (i8 192)
  %short = icmp ult <16 x i8> %shift, splat (i8 2)
  %badLead = or <16 x i1> %tooHigh, %short
  %badThree = or <16 x i1> %over3, %surrogate
  %badFour = or <16 x i1> %over4, %large
  %badRange = or <16 x i1> %badThree, %badFour
  %badShape = or <16 x i1> %wrong, %badLead
  %invalid = or <16 x i1> %badRange, %badShape
  %mask = sext <16 x i1> %invalid to <16 x i8>
  %invalidBits = call i8 @llvm.vector.reduce.or.v16i8(<16 x i8> %mask)
  %clean = icmp eq i8 %invalidBits, 0
  br i1 %clean, label %vectorOK, label %bad
vectorOK:
  %last1 = extractelement <16 x i8> %v, i32 15
  %last2 = extractelement <16 x i8> %v, i32 14
  %last3 = extractelement <16 x i8> %v, i32 13
  %partial1 = icmp uge i8 %last1, 192
  %partial2 = icmp uge i8 %last2, 224
  %partial3 = icmp uge i8 %last3, 240
  %step1 = select i1 %partial1, i64 15, i64 16
  %step2 = select i1 %partial2, i64 14, i64 %step1
  %stride = select i1 %partial3, i64 13, i64 %step2
  %advance = add i64 %i, %stride
  br label %loop
fast:
  %skip = add i64 %i, 32
  br label %loop
tail:
  %done = icmp eq i64 %left, 0
  br i1 %done, label %ok, label %first
first:
  %c = load i8, ptr %data
  %low = icmp ult i8 %c, 128
  br i1 %low, label %ascii, label %lead
ascii:
  %next = add i64 %i, 1
  br label %loop
lead:
  %offset = sub i8 %c, 194
  %valid = icmp ule i8 %offset, 50
  %pair = icmp ult i8 %c, 224
  %triple = icmp ult i8 %c, 240
  %long = select i1 %triple, i64 3, i64 4
  %size = select i1 %pair, i64 2, i64 %long
  %room = icmp uge i64 %left, %size
  %enough = and i1 %valid, %room
  br i1 %enough, label %limits, label %bad
limits:
  %p1 = getelementptr i8, ptr %data, i64 1
  %c1 = load i8, ptr %p1
  %e0 = icmp eq i8 %c, 224
  %ed = icmp eq i8 %c, 237
  %f0 = icmp eq i8 %c, 240
  %f4 = icmp eq i8 %c, 244
  %min3 = select i1 %e0, i8 160, i8 128
  %min = select i1 %f0, i8 144, i8 %min3
  %max3 = select i1 %ed, i8 159, i8 191
  %max = select i1 %f4, i8 143, i8 %max3
  %under = icmp ult i8 %c1, %min
  %over = icmp ugt i8 %c1, %max
  %range = or i1 %under, %over
  br i1 %range, label %bad, label %two
two:
  br i1 %pair, label %complete, label %third
third:
  %p2 = getelementptr i8, ptr %data, i64 2
  %c2 = load i8, ptr %p2
  %m2 = and i8 %c2, 192
  %t2 = icmp eq i8 %m2, 128
  br i1 %t2, label %three, label %bad
three:
  br i1 %triple, label %complete, label %fourth
fourth:
  %p3 = getelementptr i8, ptr %data, i64 3
  %c3 = load i8, ptr %p3
  %m3 = and i8 %c3, 192
  %t3 = icmp eq i8 %m3, 128
  br i1 %t3, label %complete, label %bad
complete:
  %after = add i64 %i, %size
  br label %loop
ok:
  ret i1 true
bad:
  ret i1 false
}
