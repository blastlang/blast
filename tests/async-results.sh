check_async_rows() {
  awk -v workers="$1" -v rows="$2" -v title="$3" '
    NR == 1 {
      if (NF != 5 || $1 <= 0 || $1 != $2) exit 1
      for (i=2; i<=5; i++) {
        if ($i <= 0) exit 1
        if (!($i in seen)) ids++
        seen[$i]++
      }
      if (ids != (workers < 4 ? workers : 4)) exit 1
      next
    }
    {
      i=NR-2
      if (NF != 11 || $1 != i || $2 != (i ? "true" : "false") || $3 != title) exit 1
      if ($4 != 1 || $5 != i || $6 != i+1 || $7 != i+2 || $8 != i+1 || $9 != i+3) exit 1
      if ($10 != title i "?#" (i+2) || $11 != title "!#" (i+1) "#" i) exit 1
    }
    END { if (NR != rows+1) exit 1 }
  ' "$4"
}
