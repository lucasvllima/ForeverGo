cd /data/local/tmp
chmod 755 target
log=/data/local/tmp/signals.txt
rm -f $log out.*
fail() { echo "FAILED: $1"; cat $log; exit 1; }
expect() { grep -qE "$1" $log || fail "no line: $1"; }
start() { FOREVERGO_SIGNAL_LOG=$log LD_PRELOAD=$PWD/libsignalrecorder.so ./target "$@" > out.$1 & target=$!; until grep -q ready out.$1; do :; done; }

start handler
kill -2 $target; wait $target; status=$?
[ $status = 58 ] || fail "handler: exit $status"
grep -q "handler sig=2 pid=$$ code=0 context=1" out.handler || fail "handler: $(cat out.handler)"
expect "SIGNAL got SIGINT\(2\) si_code=0 .*si_pid=$$ .*sender: pid=$$ .*name=\(sh\).* receiver: pid=$target .*target handler"
expect "EXIT status=-1073741510 \(0xc000013a\) pid=$target "

start default
# Recorded here from both sides; the sender has exited by the time anyone reads the log.
FOREVERGO_SIGNAL_LOG=$log LD_PRELOAD=$PWD/libsignalrecorder.so ./target send $target 2 & sender=$!
wait $target; status=$?
[ $status = 130 ] || fail "default: exit $status"
expect "SEND kill SIGINT\(2\) to pid=$target .*called from target\+0x[0-9a-f]+ sender: pid=$sender "
expect "SIGNAL got SIGINT\(2\) .*sender: pid=$sender .* receiver: pid=$target "
wait $sender
expect "START pid=$sender .*target send $target 2"
[ $(grep -c "EXIT status=0 (0x0) pid=$sender " $log) = 1 ] || fail "one EXIT line for a return from main"
grep -q "EXIT .*pid=$target " $log && fail "a signal must not look like an exit"

start default
FOREVERGO_SIGNAL_LOG=$log LD_PRELOAD=$PWD/libsignalrecorder.so ./target syscall $target
wait $target; [ $? = 130 ] || fail "tgkill"
expect "SEND syscall tgkill SIGINT\(2\) to pid=$target "
expect "SIGNAL got SIGINT\(2\) si_code=-6 \(SI_TKILL"

start ignore
before=$(grep -c SIGNAL $log)
kill -2 $target; kill -0 $target || fail "ignored signal ended the process"
kill -15 $target; wait $target; [ $? = 143 ] || fail "SIGTERM"
[ $(($before + 1)) = $(grep -c SIGNAL $log) ] || fail "an ignored signal is not a stop"

echo "signal recorder ok"
cat $log
