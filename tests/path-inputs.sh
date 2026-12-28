check_keys() {
  key_program=$1
  shift
  name=
  i=1
  : > expected-keys
  while [ "$i" -le 192 ]; do
    name="${name}x"
    printf 'page-%d' "$i" > "$name"
    set -- "$@" "$name"
    i=$((i+1))
  done
  for name in 'π💻1' 'π💻12' 'π💻123' '資料 file 1' '資料 file 2' 'clock.⏱.txt' 'temperature.🌡.txt' 'temperature.🌋.txt'; do
    printf 'page-%d' "$i" > "$name"
    set -- "$@" "$name"
    i=$((i+1))
  done
  awk 'BEGIN { for (i=200;i>=1;i--) print "page-" i; print 18528 }' > expected-keys
  "$key_program" "$@" > actual-keys 2> keys.err || { cat keys.err >&2; return 1; }
  if [ -s keys.err ]; then cat keys.err >&2; return 1; fi
  cmp expected-keys actual-keys
}
