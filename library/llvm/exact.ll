; A reduced fraction is two signed words, with a positive denominator.
; Both cross-products and their sum fit in i128 for the full i64 domain.
define internal i64 @bl_fraction(i64 %num, i64 %den) {
  %r = call i64 @bl_new(i64 0, i64 2)
  call void @bl_put(i64 %r, i64 0, i64 %num)
  call void @bl_put(i64 %r, i64 1, i64 %den)
  ret i64 %r
}
define internal i128 @bl_wide(i64 %x, i64 %index) alwaysinline {
  %v = call i64 @bl_get(i64 %x, i64 %index)
  %n = sext i64 %v to i128
  ret i128 %n
}
define internal i64 @bl_compare(i64 %x, i64 %y) {
  %a = call i128 @bl_wide(i64 %x, i64 0)
  %b = call i128 @bl_wide(i64 %x, i64 1)
  %c = call i128 @bl_wide(i64 %y, i64 0)
  %d = call i128 @bl_wide(i64 %y, i64 1)
  %left = mul i128 %a, %d
  %right = mul i128 %b, %c
  %less = icmp slt i128 %left, %right
  %greater = icmp sgt i128 %left, %right
  %positive = zext i1 %greater to i64
  %result = select i1 %less, i64 -1, i64 %positive
  ret i64 %result
}
define internal i64 @bl_neg(ptr %f, ptr %s, i64 %x) {
  %a = call i64 @bl_get(i64 %x, i64 0)
  %b = call i64 @bl_get(i64 %x, i64 1)
  %n = call i64 @bl_sub(ptr %f, ptr %s, i64 0, i64 %a)
  %r = call i64 @bl_fraction(i64 %n, i64 %b)
  ret i64 %r
}
define internal i128 @bl_abs128(i128 %v) alwaysinline {
  %negative = icmp slt i128 %v, 0
  %opposite = sub i128 0, %v
  %result = select i1 %negative, i128 %opposite, i128 %v
  ret i128 %result
}
define internal i64 @bl_normalize(ptr %f, ptr %s, i128 %num, i128 %den, i64 %decimal) {
entry:
  %zero = icmp eq i128 %den, 0
  br i1 %zero, label %divide_zero, label %init
divide_zero:
  call void @bl_error(ptr %f, ptr %s, i64 3, i64 0)
  unreachable
init:
  %an = call i128 @bl_abs128(i128 %num)
  %ad = call i128 @bl_abs128(i128 %den)
  br label %gcd
gcd:
  %x = phi i128 [%an,%init],[%y,%step]
  %y = phi i128 [%ad,%init],[%rem,%step]
  %done = icmp eq i128 %y, 0
  br i1 %done, label %reduce, label %step
step:
  %rem = urem i128 %x, %y
  br label %gcd
reduce:
  %frac = udiv i128 %ad, %x
  %mag = udiv i128 %an, %x
  %sign = xor i128 %num, %den
  %negative = icmp slt i128 %sign, 0
  %opposite = sub i128 0, %mag
  %whole = select i1 %negative, i128 %opposite, i128 %mag
  %check = icmp ne i64 %decimal, 0
  br i1 %check, label %test, label %bounds
test:
  %residue = urem i128 1000000000000000000, %frac
  %exact = icmp eq i128 %residue, 0
  br i1 %exact, label %bounds, label %inexact
inexact:
  call void @bl_error(ptr %f, ptr %s, i64 16, i64 0)
  unreachable
bounds:
  %tooLarge = icmp sgt i128 %whole, 9223372036854775807
  %tooSmall = icmp slt i128 %whole, -9223372036854775808
  %denBig = icmp ugt i128 %frac, 9223372036854775807
  %numBad = or i1 %tooLarge, %tooSmall
  %bad = or i1 %numBad, %denBig
  br i1 %bad, label %overflow, label %ok
overflow:
  call void @bl_error(ptr %f, ptr %s, i64 2, i64 0)
  unreachable
ok:
  %n = trunc i128 %whole to i64
  %d = trunc i128 %frac to i64
  %result = call i64 @bl_fraction(i64 %n, i64 %d)
  ret i64 %result
}
define internal i64 @bl_exact(ptr %f, ptr %s, i64 %op, i64 %x, i64 %y, i64 %decimal) {
  %a = call i128 @bl_wide(i64 %x, i64 0)
  %b = call i128 @bl_wide(i64 %x, i64 1)
  %c = call i128 @bl_wide(i64 %y, i64 0)
  %d = call i128 @bl_wide(i64 %y, i64 1)
  %ad = mul i128 %a, %d
  %bc = mul i128 %b, %c
  %bd = mul i128 %b, %d
  %ac = mul i128 %a, %c
  %sum = add i128 %ad, %bc
  %diff = sub i128 %ad, %bc
  %plus = icmp eq i64 %op, 43
  %times = icmp eq i64 %op, 42
  %divide = icmp eq i64 %op, 47
  %term = select i1 %plus, i128 %sum, i128 %diff
  %top = select i1 %times, i128 %ac, i128 %term
  %num = select i1 %divide, i128 %ad, i128 %top
  %den = select i1 %divide, i128 %bc, i128 %bd
  %value = call i64 @bl_normalize(ptr %f, ptr %s, i128 %num, i128 %den, i64 %decimal)
  ret i64 %value
}

; Produce one digit by ten bounded additions. A product of two signed
; 64-bit components can leave too few high bits for a direct multiply by 10.
define internal i64 @bl_round(ptr %f, ptr %s, i64 %x, i64 %y, i64 %places, i64 %mode) {
entry:
  %a = call i128 @bl_wide(i64 %x, i64 0)
  %b = call i128 @bl_wide(i64 %x, i64 1)
  %c = call i128 @bl_wide(i64 %y, i64 0)
  %d = call i128 @bl_wide(i64 %y, i64 1)
  %top = mul i128 %a, %d
  %bottom = mul i128 %b, %c
  %zero = icmp eq i128 %bottom, 0
  br i1 %zero, label %divide_zero, label %init
divide_zero:
  call void @bl_error(ptr %f, ptr %s, i64 3, i64 0)
  unreachable
init:
  %num = call i128 @bl_abs128(i128 %top)
  %den = call i128 @bl_abs128(i128 %bottom)
  %sign = xor i128 %top, %bottom
  %negative = icmp slt i128 %sign, 0
  %initial = udiv i128 %num, %den
  %remainder = urem i128 %num, %den
  %limit = select i1 %negative, i128 9223372036854775808, i128 9223372036854775807
  %tooBig = icmp ugt i128 %initial, %limit
  br i1 %tooBig, label %overflow, label %place
overflow:
  call void @bl_error(ptr %f, ptr %s, i64 2, i64 0)
  unreachable
place:
  %index = phi i64 [0,%init],[%next,%step]
  %whole = phi i128 [%initial,%init],[%added,%step]
  %rem = phi i128 [%remainder,%init],[%reduced,%step]
  %scale = phi i128 [1,%init],[%scaled,%step]
  %done = icmp eq i64 %index, %places
  br i1 %done, label %round, label %digit
digit:
  %j = phi i64 [0,%place],[%inc,%digit]
  %acc = phi i128 [0,%place],[%reduced,%digit]
  %count = phi i128 [0,%place],[%quot,%digit]
  %sum = add i128 %acc, %rem
  %larger = icmp uge i128 %sum, %den
  %diff = sub i128 %sum, %den
  %reduced = select i1 %larger, i128 %diff, i128 %sum
  %bit = zext i1 %larger to i128
  %quot = add i128 %count, %bit
  %inc = add i64 %j, 1
  %last = icmp eq i64 %inc, 10
  br i1 %last, label %step, label %digit
step:
  %next = add i64 %index, 1
  %times = mul i128 %whole, 10
  %added = add i128 %times, %quot
  %scaled = mul i128 %scale, 10
  br label %place
round:
  %twice = shl i128 %rem, 1
  %more = icmp ugt i128 %twice, %den
  %equal = icmp eq i128 %twice, %den
  %odd = trunc i128 %whole to i1
  %tie = and i1 %equal, %odd
  %even = or i1 %more, %tie
  %away = or i1 %more, %equal
  %nonzero = icmp ne i128 %rem, 0
  %positive = xor i1 %negative, true
  %floor = and i1 %negative, %nonzero
  %ceil = and i1 %positive, %nonzero
  %mode0 = icmp eq i64 %mode, 0
  %mode1 = icmp eq i64 %mode, 1
  %mode3 = icmp eq i64 %mode, 3
  %mode4 = icmp eq i64 %mode, 4
  %m4 = select i1 %mode4, i1 %ceil, i1 false
  %m3 = select i1 %mode3, i1 %floor, i1 %m4
  %m1 = select i1 %mode1, i1 %away, i1 %m3
  %up = select i1 %mode0, i1 %even, i1 %m1
  %add = zext i1 %up to i128
  %rounded = add i128 %whole, %add
  %neg = sub i128 0, %rounded
  %signed = select i1 %negative, i128 %neg, i128 %rounded
  %res = call i64 @bl_normalize(ptr %f, ptr %s, i128 %signed, i128 %scale, i64 1)
  ret i64 %res
}

define internal i64 @bl_decimal_text(i64 %x) {
entry:
  %n = call i64 @bl_get(i64 %x, i64 0)
  %d = call i64 @bl_get(i64 %x, i64 1)
  %integer = icmp eq i64 %d, 1
  br i1 %integer, label %plain, label %test
plain:
  %number = call i64 @bl_int_text(i64 %n)
  ret i64 %number
test:
  %r = urem i64 1000000000000000000, %d
  %repeat = icmp ne i64 %r, 0
  br i1 %repeat, label %fraction, label %decimal
fraction:
  %numerator = call i64 @bl_int_text(i64 %n)
  %denominator = call i64 @bl_int_text(i64 %d)
  %slot = alloca i64
  store i64 %numerator, ptr %slot
  %slash = call i64 @rt_codePoint(ptr null, ptr null, i64 47)
  call void @bl_append(ptr %slot, i64 %slash)
  call void @bl_append(ptr %slot, i64 %denominator)
  call void @bl_drop(i64 %slash)
  call void @bl_drop(i64 %denominator)
  %ratio = load i64, ptr %slot
  ret i64 %ratio
decimal:
  %negative = icmp slt i64 %n, 0
  %flipped = sub i64 0, %n
  %abs = select i1 %negative, i64 %flipped, i64 %n
  %whole = udiv i64 %abs, %d
  %rem = urem i64 %abs, %d
  %left = call i64 @bl_int_text(i64 %whole)
  %data = call ptr @bl_data(i64 %left)
  %len = call i64 @bl_len(i64 %left)
  %offset = zext i1 %negative to i64
  %buffer = alloca [48 x i8], align 8
  store i8 45, ptr %buffer
  %from = getelementptr i8, ptr %buffer, i64 %offset
  call void @llvm.memcpy.p0.p0.i64(ptr %from, ptr %data, i64 %len, i1 false)
  call void @bl_drop(i64 %left)
  %dot = getelementptr i8, ptr %from, i64 %len
  store i8 46, ptr %dot
  %count = add i64 %len, %offset
  %begin = add i64 %count, 1
  br label %loop
loop:
  %i = phi i64 [%begin,%decimal],[%next,%loop]
  %prev = phi i64 [%rem,%decimal],[%tail,%loop]
  %times = mul i64 %prev, 10
  %digit = udiv i64 %times, %d
  %tail = urem i64 %times, %d
  %small = trunc i64 %digit to i8
  %ascii = add i8 %small, 48
  %p = getelementptr i8, ptr %buffer, i64 %i
  store i8 %ascii, ptr %p
  %next = add i64 %i, 1
  %more = icmp ne i64 %tail, 0
  br i1 %more, label %loop, label %end
end:
  %text = call i64 @bl_text(ptr %buffer, i64 %next)
  ret i64 %text
}
