@bl_mldsa = private constant [10 x i8] c"ML-DSA-65\00"
@bl_slhdsa = private constant [18 x i8] c"SLH-DSA-SHA2-128s\00"
@bl_mlkem = private constant [11 x i8] c"ML-KEM-768\00"
declare ptr @OpenSSL_version(i32)
declare void @ERR_clear_error()
declare void @CRYPTO_free(ptr, ptr, i32)
declare ptr @d2i_PUBKEY(ptr, ptr, i64)
declare i32 @i2d_PUBKEY(ptr, ptr)
declare ptr @EVP_SIGNATURE_fetch(ptr, ptr, ptr)
declare void @EVP_SIGNATURE_free(ptr)
declare i32 @EVP_PKEY_is_a(ptr, ptr)
declare i32 @EVP_PKEY_get_size(ptr)
declare void @EVP_PKEY_free(ptr)
declare ptr @EVP_MD_CTX_new()
declare void @EVP_MD_CTX_free(ptr)
declare i32 @EVP_DigestVerifyInit_ex(ptr, ptr, ptr, ptr, ptr, ptr, ptr)
declare i32 @EVP_DigestVerify(ptr, ptr, i64, ptr, i64)

define internal i64 @rt_cryptoVersion(ptr %f, ptr %s) {
  %p = call ptr @OpenSSL_version(i32 0)
  %size = call i64 @strlen(ptr %p)
  %text = call i64 @bl_text(ptr %p, i64 %size)
  ret i64 %text
}

define internal i1 @bl_canonical_key(ptr %key, ptr %data, i64 %length) {
  %buffer = alloca ptr
  store ptr null, ptr %buffer
  %size = call i32 @i2d_PUBKEY(ptr %key, ptr %buffer)
  %der = load ptr, ptr %buffer
  %n = sext i32 %size to i64
  %matching = icmp eq i64 %length, %n
  %present = icmp ne ptr %der, null
  %ok = and i1 %matching, %present
  br i1 %ok, label %compare, label %finish
compare:
  %cmp = call i32 @memcmp(ptr %data, ptr %der, i64 %length)
  %same = icmp eq i32 %cmp, 0
  br label %finish
finish:
  %valid = phi i1 [false,%0],[%same,%compare]
  call void @CRYPTO_free(ptr %der, ptr null, i32 0)
  ret i1 %valid
}

define internal i32 @bl_verify_key(ptr %key, ptr %algorithm, ptr %data, i64 %length, i64 %message, i64 %signature) {
  %type = call i32 @EVP_PKEY_is_a(ptr %key, ptr %algorithm)
  %expected = icmp eq i32 %type, 1
  br i1 %expected, label %check, label %invalid
check:
  %canonical = call i1 @bl_canonical_key(ptr %key, ptr %data, i64 %length)
  %capacity = call i32 @EVP_PKEY_get_size(ptr %key)
  %required = sext i32 %capacity to i64
  %siglen = call i64 @bl_len(i64 %signature)
  %exact = icmp eq i64 %required, %siglen
  %ok = and i1 %canonical, %exact
  br i1 %ok, label %start, label %invalid
start:
  %ctx = call ptr @EVP_MD_CTX_new()
  %missing = icmp eq ptr %ctx, null
  br i1 %missing, label %error, label %init
init:
  %rc = call i32 @EVP_DigestVerifyInit_ex(ptr %ctx, ptr null, ptr null, ptr null, ptr null, ptr %key, ptr null)
  %ready = icmp eq i32 %rc, 1
  br i1 %ready, label %verify, label %finish
verify:
  %msg = call ptr @bl_data(i64 %message)
  %n = call i64 @bl_len(i64 %message)
  %sig = call ptr @bl_data(i64 %signature)
  %result = call i32 @EVP_DigestVerify(ptr %ctx, ptr %sig, i64 %siglen, ptr %msg, i64 %n)
  br label %finish
finish:
  %out = phi i32 [-1,%init],[%result,%verify]
  call void @EVP_MD_CTX_free(ptr %ctx)
  ret i32 %out
invalid:
  ret i32 0
error:
  ret i32 -1
}

define internal i64 @bl_verify_signature(ptr %f, ptr %s, ptr %algorithm, i64 %public, i64 %message, i64 %signature) {
  call void @ERR_clear_error()
  %implementation = call ptr @EVP_SIGNATURE_fetch(ptr null, ptr %algorithm, ptr null)
  %missing = icmp eq ptr %implementation, null
  br i1 %missing, label %error, label %size
size:
  call void @EVP_SIGNATURE_free(ptr %implementation)
  %length = call i64 @bl_len(i64 %public)
  %empty = icmp eq i64 %length, 0
  %oversize = icmp ugt i64 %length, 4096
  %bad = or i1 %empty, %oversize
  br i1 %bad, label %invalid, label %decode
decode:
  %cursor = alloca ptr
  %data = call ptr @bl_data(i64 %public)
  store ptr %data, ptr %cursor
  %key = call ptr @d2i_PUBKEY(ptr null, ptr %cursor, i64 %length)
  %failed = icmp eq ptr %key, null
  br i1 %failed, label %invalid, label %end
end:
  %next = load ptr, ptr %cursor
  %limit = getelementptr i8, ptr %data, i64 %length
  %exact = icmp eq ptr %next, %limit
  br i1 %exact, label %verify, label %release
verify:
  %result = call i32 @bl_verify_key(ptr %key, ptr %algorithm, ptr %data, i64 %length, i64 %message, i64 %signature)
  br label %release
release:
  %code = phi i32 [0,%end],[%result,%verify]
  call void @EVP_PKEY_free(ptr %key)
  switch i32 %code, label %error [i32 1, label %verified i32 0, label %invalid]
verified:
  call void @ERR_clear_error()
  ret i64 1
invalid:
  call void @ERR_clear_error()
  ret i64 0
error:
  call void @ERR_clear_error()
  call void @bl_error(ptr %f, ptr %s, i64 27, i64 0)
  unreachable
}

define internal i64 @rt_verifyMlDsa65(ptr %f, ptr %s, i64 %key, i64 %message, i64 %signature) {
  %ok = call i64 @bl_verify_signature(ptr %f, ptr %s, ptr @bl_mldsa, i64 %key, i64 %message, i64 %signature)
  ret i64 %ok
}

define internal i64 @rt_verifySlhDsaSha2_128s(ptr %f, ptr %s, i64 %key, i64 %message, i64 %signature) {
  %ok = call i64 @bl_verify_signature(ptr %f, ptr %s, ptr @bl_slhdsa, i64 %key, i64 %message, i64 %signature)
  ret i64 %ok
}

declare ptr @EVP_PKEY_CTX_new_from_name(ptr, ptr, ptr)
declare ptr @EVP_PKEY_CTX_new_from_pkey(ptr, ptr, ptr)
declare void @EVP_PKEY_CTX_free(ptr)
declare i32 @EVP_PKEY_keygen_init(ptr)
declare i32 @EVP_PKEY_keygen(ptr, ptr)
declare i32 @EVP_PKEY_encapsulate_init(ptr, ptr)
declare i32 @EVP_PKEY_decapsulate_init(ptr, ptr)
declare i32 @EVP_PKEY_encapsulate(ptr, ptr, ptr, ptr, ptr)
declare i32 @EVP_PKEY_decapsulate(ptr, ptr, ptr, ptr, i64)
declare i32 @CRYPTO_memcmp(ptr, ptr, i64)
declare void @OPENSSL_cleanse(ptr, i64)

define internal ptr @bl_public_copy(ptr %key) {
  %buffer = alloca ptr
  store ptr null, ptr %buffer
  %size = call i32 @i2d_PUBKEY(ptr %key, ptr %buffer)
  %der = load ptr, ptr %buffer
  %present = icmp ne ptr %der, null
  %nonempty = icmp sgt i32 %size, 0
  %ok = and i1 %present, %nonempty
  br i1 %ok, label %decode, label %finish
decode:
  %length = zext i32 %size to i64
  %public = call ptr @d2i_PUBKEY(ptr null, ptr %buffer, i64 %length)
  br label %finish
finish:
  %out = phi ptr [null,%0],[%public,%decode]
  call void @CRYPTO_free(ptr %der, ptr null, i32 0)
  ret ptr %out
}

define internal i1 @bl_kem_agreement(ptr %send, ptr %receive) {
  %wrapped = alloca [1088 x i8], align 16
  %left = alloca [32 x i8], align 16
  %right = alloca [32 x i8], align 16
  %wrappedLen = alloca i64
  %leftLen = alloca i64
  %rightLen = alloca i64
  store i64 0, ptr %wrappedLen
  store i64 0, ptr %leftLen
  store i64 32, ptr %rightLen
  %s = call i32 @EVP_PKEY_encapsulate_init(ptr %send, ptr null)
  %r = call i32 @EVP_PKEY_decapsulate_init(ptr %receive, ptr null)
  %a = icmp eq i32 %s, 1
  %b = icmp eq i32 %r, 1
  %ok = and i1 %a, %b
  br i1 %ok, label %probe, label %finish
probe:
  %query = call i32 @EVP_PKEY_encapsulate(ptr %send, ptr null, ptr %wrappedLen, ptr null, ptr %leftLen)
  %found = icmp eq i32 %query, 1
  %nw = load i64, ptr %wrappedLen
  %ns = load i64, ptr %leftLen
  %canWrap = icmp eq i64 %nw, 1088
  %canShare = icmp eq i64 %ns, 32
  %fits = and i1 %canWrap, %canShare
  %ready = and i1 %found, %fits
  br i1 %ready, label %encap, label %finish
encap:
  %made = call i32 @EVP_PKEY_encapsulate(ptr %send, ptr %wrapped, ptr %wrappedLen, ptr %left, ptr %leftLen)
  %sent = icmp eq i32 %made, 1
  %cipherLen = load i64, ptr %wrappedLen
  %secretLen = load i64, ptr %leftLen
  %full = icmp eq i64 %cipherLen, 1088
  %complete = icmp eq i64 %secretLen, 32
  %sizes = and i1 %full, %complete
  %valid = and i1 %sent, %sizes
  br i1 %valid, label %decap, label %finish
decap:
  %decoded = call i32 @EVP_PKEY_decapsulate(ptr %receive, ptr %right, ptr %rightLen, ptr %wrapped, i64 %cipherLen)
  %opened = icmp eq i32 %decoded, 1
  %received = load i64, ptr %rightLen
  %enough = icmp eq i64 %received, 32
  %compare = and i1 %opened, %enough
  br i1 %compare, label %check, label %finish
check:
  %rc = call i32 @CRYPTO_memcmp(ptr %left, ptr %right, i64 32)
  %same = icmp eq i32 %rc, 0
  br label %finish
finish:
  %matches = phi i1 [false,%0],[false,%probe],[false,%encap],[false,%decap],[%same,%check]
  call void @OPENSSL_cleanse(ptr %left, i64 32)
  call void @OPENSSL_cleanse(ptr %right, i64 32)
  ret i1 %matches
}

define internal i64 @rt_mlKem768SelfTest(ptr %f, ptr %s) {
  call void @ERR_clear_error()
  %slot = alloca ptr
  store ptr null, ptr %slot
  %generator = call ptr @EVP_PKEY_CTX_new_from_name(ptr null, ptr @bl_mlkem, ptr null)
  %absent = icmp eq ptr %generator, null
  br i1 %absent, label %failure, label %init
init:
  %start = call i32 @EVP_PKEY_keygen_init(ptr %generator)
  %ready = icmp eq i32 %start, 1
  br i1 %ready, label %generate, label %release
generate:
  %result = call i32 @EVP_PKEY_keygen(ptr %generator, ptr %slot)
  %ok = icmp eq i32 %result, 1
  br i1 %ok, label %export, label %release
export:
  %private = load ptr, ptr %slot
  %public = call ptr @bl_public_copy(ptr %private)
  %missing = icmp eq ptr %public, null
  br i1 %missing, label %release, label %contexts
contexts:
  %send = call ptr @EVP_PKEY_CTX_new_from_pkey(ptr null, ptr %public, ptr null)
  %receive = call ptr @EVP_PKEY_CTX_new_from_pkey(ptr null, ptr %private, ptr null)
  %a = icmp ne ptr %send, null
  %b = icmp ne ptr %receive, null
  %both = and i1 %a, %b
  br i1 %both, label %run, label %cleanup
run:
  %agreed = call i1 @bl_kem_agreement(ptr %send, ptr %receive)
  br label %cleanup
cleanup:
  %match = phi i1 [false,%contexts],[%agreed,%run]
  call void @EVP_PKEY_CTX_free(ptr %receive)
  call void @EVP_PKEY_CTX_free(ptr %send)
  call void @EVP_PKEY_free(ptr %public)
  br label %release
release:
  %pass = phi i1 [false,%init],[false,%generate],[false,%export],[%match,%cleanup]
  %key = load ptr, ptr %slot
  call void @EVP_PKEY_free(ptr %key)
  call void @EVP_PKEY_CTX_free(ptr %generator)
  br i1 %pass, label %success, label %failure
success:
  call void @ERR_clear_error()
  ret i64 1
failure:
  call void @ERR_clear_error()
  ret i64 0
}
