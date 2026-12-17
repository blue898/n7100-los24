#!/vendor/bin/sh
# Call audio for the Galaxy Note II on the mainline kernel.
#
# The modem (XMM6262) exchanges voice with the WM1811 codec directly over the codec's AIF2; no
# audio passes through Android. The radio HAL tells the modem to run its PCM and leaves the state
# in /data/vendor/ril/n7100_call_audio ("off" or the PCM's sample rate). This service does the
# codec's half: it keeps the "Voice call" PCM open (n7100-voice) so that AIF2 is clocked, routes
# modem -> DAC1 -> earpiece or speaker and main mic -> AIF2, and follows the speaker and mute
# buttons of the call screen by asking the audio service which device and mute state it wants.
#
# What can't be read (a slow or missing audio service, the state file while the HAL rewrites it)
# leaves the call as it is: above all it must not switch a muted microphone back on.
STATE=/data/vendor/ril/n7100_call_audio
ROUTE=/data/vendor/ril/n7100_call_route
POLL=/dev/n7100-voice.poll
WEBVIEW=/data/local/tmp/webview-command-line
log() { echo "n7100-voice: $*" > /dev/kmsg; }
m() { /vendor/bin/tinymix -D 0 "$@" >/dev/null 2>&1 || log "tinymix $* failed"; }

paths_on() {
    m "DAC1L Mixer AIF2 Switch" 1
    m "DAC1R Mixer AIF2 Switch" 1
    m "Left Output Mixer DAC Switch" 1
    m "Right Output Mixer DAC Switch" 1
    m "Earpiece Mixer Left Output Switch" 1
    m "Earpiece Mixer Right Output Switch" 1
    m "Earpiece Volume" 1
    m "Left Sidetone" "ADC/DMIC1"
    m "DAC2 Left Sidetone Volume" 12
    m "DAC2 Right Sidetone Volume" 12
    m "DAC2 Switch" 1 1
}

paths_off() {
    m "Earpiece Switch" 0
    m "Earpiece Mixer Left Output Switch" 0
    m "Earpiece Mixer Right Output Switch" 0
    m "DAC1L Mixer AIF2 Switch" 0
    m "DAC1R Mixer AIF2 Switch" 0
    m "AIF2DAC2L Mixer Left Sidetone Switch" 0
    m "AIF2DAC2R Mixer Left Sidetone Switch" 0
    m "DAC2 Switch" 0 0
    m "AIF2 Boost Volume" 0
    # what n7100-audio.sh set up for media playback
    m "Speaker Boost Volume" 3 3
    m "SPKL DAC1 Switch" 1
    m "SPKR DAC1 Switch" 1
}

route() {  # earpiece | speaker
    # for the radio HAL, which selects the modem's audio path (echo cancellation) to match
    echo $1 > $ROUTE; chmod 644 $ROUTE
    if [ "$1" = speaker ]; then
        m "Earpiece Switch" 0
        m "SPKL DAC1 Switch" 1
        m "SPKR DAC1 Switch" 1
        # the modem's voice is far below full scale: +12 dB on AIF2 and more speaker boost than media gets
        m "AIF2 Boost Volume" 2
        m "Speaker Boost Volume" 6 6
    else
        m "SPKL DAC1 Switch" 0
        m "SPKR DAC1 Switch" 0
        m "Speaker Boost Volume" 3 3
        m "AIF2 Boost Volume" 1
        m "Earpiece Switch" 1
    fi
}

mute() {  # 1 = microphone muted
    if [ "$1" = 1 ]; then v=0; else v=1; fi
    m "AIF2DAC2L Mixer Left Sidetone Switch" $v
    m "AIF2DAC2R Mixer Left Sidetone Switch" $v
}

# The PCM holder. It ends by itself when it can't open the PCM; then the call has no sound, so
# the main loop starts it again. What it has to say goes to the kernel log.
pcm_start() {  # <rate>
    /vendor/bin/n7100-voice $1 > /dev/kmsg 2>&1 &
    pid=$!
}

pcm_stop() {
    [ -n "$pid" ] && kill $pid 2>/dev/null && wait $pid 2>/dev/null
    pid=""
}

pcm_alive() {  # still a child of ours, and not one that has ended
    st=Z; parent=""
    read -r x x st parent x 2>/dev/null < /proc/$pid/stat
    [ "$st" != Z ] && [ "$parent" = $$ ]
}

read_state() {  # -> new
    new=off
    [ -e $STATE ] || return
    s=""
    read -r s 2>/dev/null < $STATE  # fails without a newline at the end, but sets s
    case "$s" in
        8000|16000|off) new=$s; bad=0 ;;
        # empty while the HAL rewrites the file; only if it stays like that, the call is over
        *) bad=$((bad + 1)); [ $bad -ge 20 ] || new=$cur ;;
    esac
}

poll_audio() {  # -> nr (device), nm (mute), nv (call volume line); empty = not known
    nr=""; nm=""; nv=""
    # the system dumpsys: the one on the vendor PATH talks to vndbinder, where there is no "audio"
    /system/bin/timeout 3 /system/bin/dumpsys audio > $POLL 2>/dev/null || return
    /system/bin/grep -e "Active communication device" -e "mic mute" -e "^   Current: " $POLL > $POLL.lines
    while read -r line; do
        case "$line" in
            *"Active communication device"*"type:speaker"*) nr=speaker ;;
            *"Active communication device"*) nr=earpiece ;;
            *"mic mute"*"=true"*) nm=1 ;;
            *"mic mute"*"=false"*) [ -n "$nm" ] || nm=0 ;;
            # the first stream listed is STREAM_VOICE_CALL: "Current: 1 (earpiece): 4, 2 (speaker): 9, ..."
            "Current: "*) [ -n "$nv" ] || nv="$line" ;;
        esac
    done < $POLL.lines
}

# Not call audio, but it needs root and has no better home yet:
device_setup() {
    # The vibrator's PWM is clocked from ACLK100, and the bus-peri devfreq device switches that
    # clock between 55 and 97.8 MHz with the system load. The PWM is programmed for the rate at
    # the moment a vibration starts, so the LRA's drive frequency jumped between about 205 Hz (its
    # resonance) and 365 Hz, a buzz instead of a vibration. Keep the bus at its upper point, where
    # Samsung's kernel ran it all the time.
    echo 100000000 > /sys/class/devfreq/bus-peri/min_freq 2>/dev/null

    # Keep a reserve of freed, background-cleared display buffers (exynos-drm, our kernel): a
    # window surface needs three 3.7 MB buffers and clearing one takes about 20 ms otherwise.
    echo 8 > /sys/module/exynosdrm/parameters/gem_pool 2>/dev/null

    # Switches for the system WebView, i.e. the browser and apps with web views (it reads this
    # file on userdebug builds only):
    # - rasterise on the GPU although Chromium's list doesn't trust the Mali-400
    # - play sound through OpenSL ES, not AAudio: web pages with Web Audio got a buffer of 40 ms,
    #   the audio HAL takes 93 ms at a time, so more than half of the sound was missing
    # A file with anything else in it (also an empty one) is somebody's own and stays.
    gpu="webview --ignore-gpu-blocklist --enable-gpu-rasterization"
    if [ -e $WEBVIEW ]; then
        have=""
        read -r have < $WEBVIEW
        [ "$have" = "$gpu" ] || return
    fi
    rm -f $WEBVIEW.new
    echo "$gpu --disable-features=UseAAudioDriver" > $WEBVIEW.new &&
        chmod 644 $WEBVIEW.new && mv -f $WEBVIEW.new $WEBVIEW
}

device_setup
cur=off; pid=""; r=""; mu=""; vol=""; bad=0; ended=0
paths_off
while true; do
    read_state
    if [ "$new" != "$cur" ]; then
        pcm_stop
        if [ "$new" = off ]; then
            paths_off; r=""; mu=""; vol=""
        else
            [ "$cur" = off ] && paths_on
            pcm_start $new
            ended=0
        fi
        log "call audio $new"
        cur=$new
    fi
    if [ "$cur" = off ]; then
        sleep 0.5
        continue
    fi
    if ! pcm_alive; then
        wait $pid 2>/dev/null; code=$?
        ended=$((ended + 1))
        # every time at first, then about once in 20 s
        if [ $ended -le 3 ] || [ $((ended % 20)) = 0 ]; then
            log "the voice PCM ended (status $code), starting it again ($ended)"
        fi
        pcm_start $cur
        sleep 0.5
    fi

    poll_audio
    # no answer yet at the start of a call: earpiece, microphone on
    [ -n "$nr" ] || nr=${r:-earpiece}
    [ -n "$nm" ] || nm=${mu:-0}
    [ "$nr" != "$r" ] && { route $nr; r=$nr; vol=""; }
    [ "$nm" != "$mu" ] && { mute $nm; mu=$nm; }

    # call volume: index 1..15 of the device in use -> AIF2 DAC, 96 = 0 dB, 1.5 dB per index, so the
    # lowest setting is 21 dB down and still audible
    idx=""
    case "$nv" in
        *"($r): "*) idx=${nv#*"($r): "}; idx=${idx%%,*} ;;
        *"(default): "*) idx=${nv#*"(default): "}; idx=${idx%%,*} ;;
    esac
    case "$idx" in [0-9]|1[0-5]) nvol=$((96 - (15 - idx) * 2)) ;; *) nvol=${vol:-96} ;; esac
    [ "$nvol" != "$vol" ] && { m "AIF2DAC Volume" $nvol $nvol; vol=$nvol; }
    sleep 0.2
done
