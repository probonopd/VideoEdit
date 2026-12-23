#!/bin/sh
# Plays the helper program for t_SpeechRecognizer: takes the job, writes it to
# the file "job" beside itself and then does what the name of the sound file
# says.
here=$(dirname "$0")
tab=$(printf '\t')
[ "$1" = --check ] && { printf 'hello\t1\tnone\tCPU\n'; exit 0; }
echo $$ >"$here/pid"
printf 'hello\t1\tnone\tCPU\n'
: >"$here/job"
while IFS= read -r line; do
  printf '%s\n' "$line" >>"$here/job"
  case $line in
    "file$tab"*) file=${line#*"$tab"} ;;
    go) break ;;
  esac
done

segment() {
  printf 'segment\t%s.250\t%s.500\tde\t Hallo,\\tWelt.\n' "$1" "$1"
  printf 'word\t%s.250\t%s.400\t0.750\t Hallo,\n' "$1" "$1"
  printf 'word\t%s.400\t%s.500\t0.500\t Welt.\n' "$1" "$1"
  printf 'end\nprogress\t%s.000\t100.000\n' "$(($1 + 1))"
}

case $file in
  *good) printf 'language\tde\t0.990\n'; segment 1; segment 2
         printf 'done\n' ;;
  *crash) segment 1; kill -SEGV $$ ;;
  *cut) printf 'segment\t1.000\t2.0' ;;
  *quiet) exit 0 ;;
  *rubbish) printf 'something\telse\n'; printf 'done\n' ;;
  *latin) printf 'segment\t1.000\t2.000\tde\t\374\nend\ndone\n' ;;
  *unreadable) printf 'error\tunreadable\tno sound\n'; exit 1 ;;
  *nomodel) printf 'error\tnomodel\tbroken\n'; exit 1 ;;
  *many) i=0; while [ $i -lt 2000 ]; do segment $i; i=$((i + 1)); done
         printf 'done\n' ;;
  *slow) i=0; while [ $i -lt 1000 ]; do segment $i; i=$((i + 1)); sleep 0.1
         done; printf 'done\n' ;;
esac
