#!/usr/bin/env bash
# 18-health.sh — derleme kokpiti: faz · % · ETA · CPU · RAM/swap · out · uyarılar
#
#   bash scripts/18-health.sh              # tek seferlik detaylı rapor
#   bash scripts/18-health.sh -w           # saniyede bir, yerinde güncelleme (Ctrl+C ile çık)
#   bash scripts/18-health.sh -w 5         # 5 sn'de bir
#   bash scripts/18-health.sh --json       # tek satır JSON (script'ler için)
#
# ETA yöntemi: /tmp/a15-health.state içinde (zaman, yüzde, out-bayt) örnekleri
# tutulur; son ~20 dakikanın eğimi ile kalan süre hesaplanır. Tahmin, örnek
# biriktikçe iyileşir (ilk çağrıda "ölçülüyor" der).
set -uo pipefail

SRC="${SRC:-$HOME/infinity-x}"
LOGDIR="${LOGDIR:-$HOME/a15-logs}"
LOG="${LOG:-$LOGDIR/build.log}"
STATE="${STATE:-/tmp/a15-health.state}"
WATCH=0; INTERVAL=1; JSON=0; LITE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --lite) LITE=1; shift ;;
        -w|--watch) WATCH=1; [[ "${2:-}" =~ ^[0-9]+$ ]] && { INTERVAL="$2"; shift; }; shift ;;
        --json)     JSON=1; shift ;;
        -h|--help)  sed -n '2,14p' "$0"; exit 0 ;;
        *) echo "bilinmeyen: $1" >&2; exit 2 ;;
    esac
done

# ── renkler ────────────────────────────────────────────────────────────────
if [ -t 1 ]; then
    B=$'\033[1m'; DIM=$'\033[90m'; R=$'\033[0m'
    GRN=$'\033[32m'; YEL=$'\033[33m'; RED=$'\033[31m'; CYA=$'\033[36m'; MAG=$'\033[35m'
else
    B=""; DIM=""; R=""; GRN=""; YEL=""; RED=""; CYA=""; MAG=""
fi

bar() {  # bar <yüzde> <genişlik>
    local p=${1:-0} w=${2:-28} f i out=""
    [ "$p" -lt 0 ] && p=0; [ "$p" -gt 100 ] && p=100
    f=$(( p * w / 100 ))
    for ((i=0;i<w;i++)); do
        [ "$i" -lt "$f" ] && out+="█" || out+="░"
    done
    printf '%s' "$out"
}

gb() { awk -v k="$1" 'BEGIN{printf "%.1f", k/1048576}'; }
human_sec() {
    local s=${1:-0}
    [ "$s" -lt 0 ] && { printf '?'; return; }
    printf '%dh%02dm' $((s/3600)) $(( (s%3600)/60 ))
}

# ── toplayıcılar ───────────────────────────────────────────────────────────
log_age() { [ -s "$LOG" ] && echo $(( $(date +%s) - $(stat -c %Y "$LOG") )) || echo 0; }
# GERÇEK derleme adımı: iki biçim desteklenir
#   soong/kati : "[ 34% 23871/70214]"
#   ninja      : "[23871/70214]"   (20-resume.sh bu biçimi üretir)
last_progress() {
    local l
    l="$(tail -n 4000 "$LOG" 2>/dev/null | grep -oE '\[ *[0-9]+% [0-9]+/[0-9]+\]' 2>/dev/null \
         | awk '{ d=$NF; sub(/\]/,"",d); split(d,p,"/"); if (p[2]+0 >= 1000) print }' | tail -1)"
    if [ -z "$l" ]; then
        l="$(tail -n 4000 "$LOG" 2>/dev/null | grep -oE '\[[0-9]+/[0-9]+\]' 2>/dev/null \
             | awk '{ d=$0; gsub(/[\[\]]/,"",d); split(d,p,"/"); if (p[2]+0 >= 1000) last=sprintf("[ %d%% %s]", p[1]*100/p[2], d) } END{ if (last!="") print last }')"
    fi
    printf '%s' "$l"
}
kati_seen() { grep -q 'finishing Make packaging rules' "$LOG" 2>/dev/null && echo 1 || echo 0; }
nj_step()   { local f="$SRC/out/.ninja_log" hf="$LOGDIR/.health-step-max" v=0 m=0
    [ -s "$f" ] && v=$(( $(wc -l < "$f") - 1 )); [ "$v" -lt 0 ] && v=0
    if [ -s "$hf" ]; then read -r m < "$hf" 2>/dev/null; fi
    case "${m:-}" in ''|*[!0-9]*) m=0 ;; esac
    # log sıfırlandıysa yüksek damga korunur (yüzde geri sarmasın)
    if [ "$v" -ge "$m" ]; then printf '%s\n' "$v" > "$hf" 2>/dev/null || true; echo "$v"
    else echo "$m"; fi; }
nj_total()  { grep -aoE '\[[0-9]+/[0-9]+\]' "$LOG" 2>/dev/null | tail -1 | grep -oE '/[0-9]+' | tr -d '/'; }
# Grafiğin GERÇEK toplam hedef sayısı: ninja dosyalarındaki `build` kenarları
# (combined + subninja/include zinciri). Arka planda, 15 dk önbellekle hesaplanır.
# Ninja'nın ekrandaki "/N" değeri devam koşusunda KALAN iştir (209669 → 167212),
# bu yüzden payda olarak kullanılamaz.
graph_total() {
    local cache="$LOGDIR/.health-graphtotal" now t v
    now=$(date +%s)
    if [ -s "$cache" ]; then IFS=: read -r t v < "$cache"; fi
    case "${t:-}" in ''|*[!0-9]*) t=0 ;; esac
    case "${v:-}" in ''|*[!0-9]*) v=0 ;; esac
    if [ "${LITE:-0}" != "1" ] && [ $(( now - t )) -ge 900 ] && [ ! -e "$cache.lock" ]; then
        : > "$cache.lock" 2>/dev/null || true
        (
            python3 - "$SRC/out" > "$cache.tmp" 2>/dev/null <<'PYEOF'
import os, sys
root = sys.argv[1]
seen, todo, total = set(), [], 0
for name in ("combined-infinity_a15.ninja",):
    p = os.path.join(root, name)
    if os.path.exists(p):
        todo.append(p)
while todo and len(seen) < 200:
    f = todo.pop()
    rp = os.path.realpath(f)
    if rp in seen:
        continue
    seen.add(rp)
    try:
        with open(f, errors="replace") as fh:
            for line in fh:
                if line.startswith("build "):
                    total += 1
                elif line.startswith(("subninja ", "include ")):
                    ref = line.split(None, 1)[1].strip()
                    cand = ref if os.path.isabs(ref) else os.path.join(root, ref)
                    if os.path.exists(cand):
                        todo.append(cand)
    except OSError:
        pass
print(total)
PYEOF
            printf '%s:%s\n' "$(date +%s)" "$(cat "$cache.tmp" 2>/dev/null || echo 0)" > "$cache"
            rm -f "$cache.tmp"
        ) &
        rm -f "$cache.lock"
    fi
    if [ "$v" -le 0 ]; then          # henüz hesaplanmadıysa logdaki en büyük N
        v="$(cat "$LOGDIR/.health-maxtotal" 2>/dev/null || echo 0)"
        case "${v:-}" in ''|*[!0-9]*) v=0 ;; esac
    fi
    echo "$v"
}
# bu koşunun sayacı: son "[k/N]" (ninja devam ederken 1'den başlar)
run_step()  { last_progress | grep -oE '[0-9]+/[0-9]+' | tail -1; }
# log canlı değilse (eski 20-resume sürümü tur sonunda yazıyordu) ilerleme
# out/.ninja_log'dan okunur: ninja her tamamlanan hedefi oraya ANINDA yazar.
pct_now() {
    # MUTLAK yüzde: tamamlanan hedef / grafik toplamı (restart yanılsaması olmaz)
    local st tot p
    st="$(nj_step)"; tot="$(graph_total)"
    # payda tamamlanandan küçükse (grafik küçüldü/ölçüm eksik) → tamamlananı payda al
    [ "${tot:-0}" -gt 0 ] && [ "${st:-0}" -gt "$tot" ] && tot="$st"
    if [ -n "$st" ] && [ "${tot:-0}" -gt 0 ]; then
        p=$(( st * 100 / tot )); [ "$p" -gt 100 ] && p=100
        echo "$p"; return
    fi
    last_progress | grep -oE '[0-9]+%' | tr -d '%'
}
step_now()  {
    local st tot
    st="$(nj_step)"; tot="$(graph_total)"
    [ "${tot:-0}" -gt 0 ] && [ "${st:-0}" -gt "$tot" ] && tot="$st"
    if [ -n "$st" ] && [ "${tot:-0}" -gt 0 ]; then
        echo "$st/$tot"; return
    fi
    last_progress | grep -oE '[0-9]+/[0-9]+' | tail -1
}
out_bytes() {
    # `du -sb out/` on binlerce dosyada saniyeler sürer → ASLA senkron çalıştırma.
    # Arka planda en fazla 2 dakikada bir yenilenir; render her zaman önbelleği okur.
    local cache="$LOGDIR/.health-out" now t b
    now=$(date +%s)
    if [ -s "$cache" ]; then IFS=: read -r t b < "$cache"; fi
    case "${t:-}" in ''|*[!0-9]*) t=0 ;; esac
    case "${b:-}" in ''|*[!0-9]*) b=0 ;; esac
    if [ "${LITE:-0}" != "1" ] && [ $(( now - t )) -ge 120 ]; then
        local lk="$cache.lock" lk_age
        lk_age=$(( now - $(stat -c %Y "$lk" 2>/dev/null || echo 0) ))
        if [ ! -e "$lk" ] || [ "$lk_age" -ge 300 ]; then
            : > "$lk" 2>/dev/null || true
            ( du -sb "$SRC/out" 2>/dev/null | cut -f1 > "$cache.tmp" \
              && printf '%s:%s
' "$(date +%s)" "$(cat "$cache.tmp" 2>/dev/null || echo 0)" > "$cache" ) &
            rm -f "$cache.tmp"
        fi
    fi
    [ -e "$cache.lock" ] && [ $(( now - $(stat -c %Y "$cache.lock" 2>/dev/null || echo 0) )) -gt 240 ] && rm -f "$cache.lock"
    echo "$b"
}
swap_gb()   { free -g | awk '/Swap:/{print $2}'; }
swap_used() { free -g | awk '/Swap:/{print $3}'; }
mem_avail() { awk '/MemAvailable/{printf "%d", $2/1048576}' /proc/meminfo; }
mem_total() { awk '/MemTotal/{printf "%d", $2/1048576}' /proc/meminfo; }
disk_gb()   { df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9'; }
stall_cnt() {
    local f="$LOGDIR/.health-stall" now t n
    now=$(date +%s)
    if [ -s "$f" ]; then IFS=: read -r t n < "$f"; fi
    case "${t:-}" in ''|*[!0-9]*) t=0 ;; esac
    case "${n:-}" in ''|*[!0-9]*) n=0 ;; esac
    if [ $(( now - t )) -ge 20 ]; then
        n=$(tail -n 3000 "$LOG" 2>/dev/null | grep -c 'memory stall')
        printf '%s:%s
' "$now" "$n" > "$f" 2>/dev/null || true
    fi
    echo "$n"
}
stall_last(){ grep -oE 'memory stall [0-9.]+[a-z]*s/s' "$LOG" 2>/dev/null | tail -1 | sed 's/memory stall //'; }
oom_cnt() {
    local f="$LOGDIR/.health-oom" now t n
    now=$(date +%s)
    if [ -s "$f" ]; then IFS=: read -r t n < "$f"; fi
    case "${t:-}" in ''|*[!0-9]*) t=0 ;; esac
    case "${n:-}" in ''|*[!0-9]*) n=0 ;; esac
    if [ $(( now - t )) -ge 60 ]; then
        n=$(dmesg 2>/dev/null | grep -c 'Out of memory: Killed process')
        case "${n:-}" in ''|*[!0-9]*) n=0 ;; esac
        printf '%s:%s\n' "$now" "$n" > "$f" 2>/dev/null || true
    fi
    echo "$n"
}

cpu_sample() {  # önceki kareye göre /proc/stat farkı — BEKLEMEZ (sleep yok)
    local f="$LOGDIR/.health-cpu" idle tot p_idle p_tot dt di
    read -r idle tot < <(awk '/^cpu /{print $5, $2+$3+$4+$5+$6+$7+$8+$9}' /proc/stat)
    [ -s "$f" ] && read -r p_idle p_tot < "$f"
    printf '%s %s\n' "$idle" "$tot" > "$f" 2>/dev/null || true
    dt=$(( tot - ${p_tot:-$tot} )); di=$(( idle - ${p_idle:-$idle} ))
    if [ "$dt" -le 0 ]; then echo 0; return; fi
    echo $(( (dt - di) * 100 / dt ))
}

phase() {
    if grep -q -- '--- BITTI ---' "$LOG" 2>/dev/null; then echo "bitti"; return; fi
    if [ -f "$LOGDIR/last-failure.txt" ] && [ "$LOGDIR/last-failure.txt" -nt "$LOG" ]; then echo "hata"; return; fi
    if pgrep -x soong_build >/dev/null 2>&1; then echo "analiz"; return; fi
    if pgrep -x ninja >/dev/null 2>&1; then echo "derleme"; return; fi
    if grep -q 'finishing Make packaging rules' "$LOG" 2>/dev/null && ! grep -qE '^ \[ *[0-9]+% ' "$LOG" 2>/dev/null; then :; fi
    if [ -n "$(pct_now)" ]; then echo "derleme"; return; fi
    if [ "$(kati_seen)" = "1" ]; then echo "kati"; return; fi
    if grep -q 'Running globs' "$LOG" 2>/dev/null; then echo "analiz"; return; fi
    echo "hazırlık"
}

# ── ETA ────────────────────────────────────────────────────────────────────
# 1 sn'lik örneklerde "önceki örnek" çok yakın olacağı için referans, en az
# 45 sn eski EN YENİ örnektir (yoksa en eski örnek). Böylece tahmin titreşmez.
eta_minutes() {
    local now p out ref_t ref_p dt dp
    now=$(date +%s); p="$(pct_now)"; out="$(out_bytes)"; out="${out:-0}"
    [ -z "$p" ] && { echo ""; return; }
    mkdir -p "$(dirname "$STATE")" 2>/dev/null || true
    printf '%s:%s:%s\n' "$now" "$p" "$out" >> "$STATE" 2>/dev/null
    tail -n 300 "$STATE" > "$STATE.tmp" 2>/dev/null && mv "$STATE.tmp" "$STATE" 2>/dev/null

    read -r ref_t ref_p < <(awk -F: -v now="$now" '
        { if (n==0) { ft=$1; fp=$2 } n++
          if ($1 <= now-45 && $1 >= bt) { bt=$1; bp=$2 } }
        END { if (bt>0) print bt, bp; else if (n>0) print ft, fp }' "$STATE" 2>/dev/null)
    [ -z "${ref_t:-}" ] && { echo ""; return; }

    dt=$(( now - ref_t )); dp=$(( p - ${ref_p:-0} ))
    [ "$dt" -lt 30 ] && { echo ""; return; }      # yeterli zaman geçmedi
    [ "$dp" -le 0 ] && { echo ""; return; }        # ilerleme yok → tahmin yok
    echo $(( (100 - p) * dt / dp / 60 ))
}

# ── ana rapor ──────────────────────────────────────────────────────────────
render() {
    local ph elapsed cpu outb outmb outrate p step av tot sw swu dis age on ow
    ph="$(phase)"
    p="$(pct_now)"; step="$(step_now)"
    av="$(mem_avail)"; tot="$(mem_total)"; sw="$(swap_gb)"; swu="$(swap_used)"
    dis="$(disk_gb)"; outb="$(out_bytes)"; outb="${outb:-0}"; outmb=$(( outb / 1048576 ))
    age="$(log_age)"; on="$(stall_cnt)"; ow="$(oom_cnt)"
    cpu="$(cpu_sample)"

    # 08 süreci yaşı
    local p8 el8=""
    p8="$(pgrep -f '08-wsl-build.sh' | head -1)"
    if [ -n "$p8" ]; then
        el8="$(ps -o etime= -p "$p8" 2>/dev/null | tr -d ' ')"
    elif [ -f "$LOGDIR/build.start" ]; then
        # 20-resume ile derlerken (08 yok) süre build.start'tan hesaplanır
        local st nw
        st="$(cat "$LOGDIR/build.start" 2>/dev/null)"
        case "$st" in
            ''|*[!0-9]*) ;;
            *)
                nw=$(date +%s)
                el8="$(awk -v s=$(( nw - st )) 'BEGIN{printf "%02d:%02d:%02d", s/3600, (s%3600)/60, s%60}')"
                ;;
        esac
    fi

    local eta eta_txt="—"
    eta="$(eta_minutes)"
    if [ -n "$eta" ]; then eta_txt="~$(human_sec $(( eta * 60 )))"; fi

    if [ "$JSON" = "1" ]; then
        printf '{"phase":"%s","pct":"%s","step":"%s","cpu":%s,"mem_total_gb":%s,"mem_avail_gb":%s,"swap_gb":%s,"swap_used_gb":%s,"out_mb":%s,"disk_gb":%s,"stall_count":%s,"stall_last":"%s","oom":%s,"log_age_s":%s,"eta_min":%s}\n' \
            "$ph" "${p:-0}" "${step:-0/0}" "${cpu:-0}" "$tot" "$av" "$sw" "$swu" "$outmb" "$dis" "$on" "$(stall_last)" "$ow" "$age" "${eta:-null}"
        return
    fi

    printf '%s━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━%s\n' "$CYA" "$R"
    local spin="⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"
    local sp="${spin:$(( ${FRAME:-0} % 10 )):1}"
    [ "$WATCH" = "1" ] || sp="·"
    printf ' %sA15 DERLEME KOKPİTİ%s  %s%s%s  %s\n' "$B" "$R" "$DIM" "$sp" "$R" "$(date '+%F %T')"
    printf '%s━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━%s\n' "$CYA" "$R"

    # 1) FAZ
    local pc color
    case "$ph" in
        analiz)  pc="$YEL"; color="$MAG" ;;
        kati)    pc="$YEL"; color="$YEL" ;;
        derleme) pc="$GRN"; color="$GRN" ;;
        bitti)   pc="$GRN"; color="$GRN" ;;
        hata)    pc="$RED"; color="$RED" ;;
        *)       pc="$DIM"; color="$DIM" ;;
    esac
    local ph_label
    case "$ph" in
        analiz)  ph_label="ANALİZ (soong)" ;;
        kati)    ph_label="KATI (modül kuralları)" ;;
        derleme) ph_label="DERLEME (ninja)" ;;
        bitti)   ph_label="BİTTİ" ;;
        hata)    ph_label="HATA" ;;
        *)       ph_label="HAZIRLIK" ;;
    esac
    printf '\n %sFAZ%s      %s%s%s\n' "$B" "$R" "$color" "$ph_label" "$R"
    if [ -n "$p" ]; then
        local runinfo=""
        local rs rt
        rs="$(run_step)"; rt="$(graph_total)"
        if [ -n "$rs" ] && [ -n "$rt" ]; then
            runinfo="  ${DIM}· bu koşu ${rs}${R}"
        fi
        printf ' %sİLERLEME%s  [%s] %s%s%%%s  toplam %s%s\n' "$B" "$R" "$(bar "$p" 30)" "$B" "$p" "$R" "$step" "$runinfo"
    else
        case "$ph" in
            analiz) printf ' %sİLERLEME%s  %ssoong analizi: 70.214 hedefin grafiği kuruluyor (sayısal %% derleme fazında)%s\n' "$B" "$R" "$DIM" "$R" ;;
            kati)   printf ' %sİLERLEME%s  %skati/make: modül kuralları (40 adım)%s\n' "$B" "$R" "$DIM" "$R" ;;
            *)      printf ' %sİLERLEME%s  %s(hazırlık — henüz yüzde yok)%s\n' "$B" "$R" "$DIM" "$R" ;;
        esac
    fi
    printf ' %sSÜRE%s      script %s · log %ss önce yazıldı · ETA %s%s%s\n' \
        "$B" "$R" "${el8:-yok}" "$age" "$B" "$eta_txt" "$R"

    # 2) CPU / BELLEK
    printf '\n %sKAYNAK%s\n' "$B" "$R"
    local ccpu
    ccpu="$(printf '%3s' "$cpu")"
    printf '   CPU      %s %s%s%%%s   yük %s / %s çekirdek   clang×%s\n' \
        "$(bar $(( cpu > 100 ? 100 : cpu )) 12)" "$B" "$ccpu" "$R" \
        "$(cut -d' ' -f1 /proc/loadavg)" "$(nproc)" "$(pgrep -c clang 2>/dev/null | head -1 || true)"

    local memp=0
    [ "$tot" -gt 0 ] && memp=$(( (tot - av) * 100 / tot ))
    printf '   RAM      %s %s%s/%s GB  %s%%%s  (boşta %s GB)\n' \
        "$(bar "$memp" 12)" "$B" "$(( tot - av ))" "$tot" "$memp" "$R" "$av"

    local swp=0
    [ "$sw" -gt 0 ] && swp=$(( swu * 100 / sw ))
    local swcolor="$GRN"; [ "$swp" -ge 70 ] && swcolor="$YEL"; [ "$swp" -ge 90 ] && swcolor="$RED"
    printf '   SWAP     %s %s%s/%s GB  %s%s%%%s  swappiness %s\n' \
        "$(bar "$swp" 12)" "$B" "$swu" "$sw" "$swcolor" "$swp" "$R" \
        "$(cat /proc/sys/vm/swappiness 2>/dev/null)"

    printf '   DISK     %s GB boş   ·   %sstall%s %s kez (son: %s)\n' \
        "$dis" "$B" "$R" "$on" "$(stall_last)"
    local rate_txt=""
    if [ -s "$STATE" ] && [ "${outb:-0}" -gt 0 ]; then
        rate_txt=$(awk -F: -v outb="$outb" '
            NR==1{t0=$1;o0=$3} {t1=$1;o1=$3}
            END{ if (t1>t0 && t1-t0>60) printf "  (%.0f MB/dk)", (o1-o0)/1048576/((t1-t0)/60) }' "$STATE" 2>/dev/null)
    fi
    local out_note=""
    [ "${outb:-0}" -eq 0 ] && out_note=" ${DIM}(ölçülüyor… arka planda)${R}"
    printf '   OOM      %s%s%s   ·   out %s MB%s%s\n' \
        "$([ "$ow" -gt 0 ] && echo "$RED" || echo "$GRN")" "$ow" "$R" "$outmb" "$rate_txt" "$out_note"

    # 3) SÜREÇLER
    printf '\n %sSÜREÇLER%s\n' "$B" "$R"
    local line
    ps -eo pid,etimes,%cpu,rss,comm --sort=-rss 2>/dev/null \
      | awk 'NR==1{printf "   %-7s %-9s %-6s %-8s %s\n", "PID","SÜRE","CPU%","RSS(MB)","AD"}
             NR>1 && ($5=="soong_build"||$5=="soong_ui"||$5=="clang"||$5=="siso"||$5=="ninja"||$5=="java"||$5=="kati"||$5=="linker"||$5=="cc1plus"||$5=="rustc"||$5=="python3"||$5=="aapt2"||$5=="d8"||$5=="r8") \
               {c++; if(c<=7) printf "   %-7s %-9s %-6s %-8s %s\n", $1,
                    sprintf("%dh%02dm",$2/3600,($2%3600)/60), $3, int($4/1024), $5}' \
      | head -9
    if ! pgrep -f 'soong_ui|soong_build|siso|ninja|clang|rustc|javac|java ' >/dev/null 2>&1; then
        printf '   %s(aktif derleme süreci yok)%s\n' "$DIM" "$R"
    fi

    # 4) İLERLEME HIZI / UYARILAR
    printf '\n %sDURUM%s\n' "$B" "$R"
    local alerts=0
    if [ "$ph" = "hata" ]; then
        printf '   %s✗ derleme ölmüş → %s/last-failure.txt%s\n' "$RED" "$LOGDIR" "$R"; alerts=$((alerts+1))
    fi
    if [ "$ow" -gt 0 ]; then printf '   %s✗ %s kez OOM kill → swap/RAM yetersiz%s\n' "$RED" "$ow" "$R"; alerts=$((alerts+1)); fi
    if [ "$sw" -gt 0 ] && [ "$(( sw - swu ))" -lt 4 ]; then
        printf '   %s! swap neredeyse dolu (%s GB boş)%s\n' "$YEL" "$(( sw - swu ))" "$R"; alerts=$((alerts+1)); fi
    # RAM dolu olması analizde NORMAL; kritik olan takasın da tükenmesi
    if [ "$av" -lt 2 ] && [ "$sw" -gt 0 ] && [ "$(( sw - swu ))" -ge 8 ]; then
        printf '   %s· RAM dolu, takas devrede (%s GB boş) — analizde normal%s\n' "$DIM" "$(( sw - swu ))" "$R"
    elif [ "$av" -lt 2 ] && [ "$(( sw - swu ))" -lt 8 ]; then
        printf '   %s! RAM + takas kritik (RAM boşta %s GB, swap boşta %s GB)%s\n' "$RED" "$av" "$(( sw - swu ))" "$R"
        alerts=$((alerts+1))
    fi
    if [ "$age" -gt 600 ] && pgrep -x soong_build >/dev/null 2>&1; then
        printf '   %s! log %ss sessiz + soong çalışıyor (analiz takasta olabilir)%s\n' "$YEL" "$age" "$R"; alerts=$((alerts+1)); fi
    if [ "$ph" = "analiz" ]; then
        local el_s=0
        if [ -n "${el8:-}" ]; then
            el_s=$(awk -F'[-:]' '{ if (NF==3) print $1*3600+$2*60+$3; else print $1*60+$2 }' <<< "$el8")
        fi
        if [ "${el_s:-0}" -gt 0 ]; then
            local rem=$(( 85*60 - el_s )); [ "$rem" -lt 0 ] && rem=0
            printf '   %s· analiz ~%s geçti; kaba ETA %s (normal 70-100 dk)%s\n' \
                "$DIM" "$(human_sec "$el_s")" "$(human_sec "$rem")" "$R"
        else
            printf '   %s· analiz aşaması: normal 70-100 dk; "memory stall" satırları beklenen%s\n' "$DIM" "$R"
        fi
    fi
    if [ "$ph" = "derleme" ] && [ -n "$eta" ]; then
        printf '   %s· kalan tahmini süre: %s (son 20 dk eğimi)%s\n' "$DIM" "$eta_txt" "$R"
    fi
    [ "$alerts" -eq 0 ] && printf '   %s✓ uyarı yok%s\n' "$GRN" "$R"

    local hint="izleme: 18-health.sh -w $INTERVAL (Ctrl+C)   ·   ham log: tail -f $LOG"
    [ "$WATCH" = "1" ] && hint="CANLI · ${INTERVAL}s   ·   çıkış Ctrl+C   ·   ham log: tail -f $LOG"
    [ "${LAST_MS:-0}" -gt 400 ] && hint="$hint   ·   kare ${LAST_MS}ms"
    printf '\n %s%s%s\n\n' "$DIM" "$hint" "$R"
}

if [ "$WATCH" = "1" ]; then
    FRAME=0
    if [ -t 1 ] || [ "${A15_FORCE_TTY:-0}" = "1" ]; then
        # ── yerinde (diff) güncelleme: tam ekran silme YOK, sadece değişen satırlar
        PREV=(); FIRST=1; FORCE_REDRAW=0
        printf '\033[?25l'                                  # imleç gizle (titremesin)
        trap 'printf "\033[?25h"; printf "\033[%d;1H\n" "$(( ${#PREV[@]} + 1 ))"; exit 0' INT TERM
        trap 'FORCE_REDRAW=1' WINCH                          # pencere boyutu değişti → tam çiz
        while :; do
            frame_ms=$(( $(date +%s%N) / 1000000 ))
            mapfile -t CUR < <(render)
            if [ "$FIRST" = "1" ] || [ "$FORCE_REDRAW" = "1" ]; then
                printf '\033[2J\033[H'                          # yalnız ilk karede temizle
                printf '%s\n' "${CUR[@]}"
                FIRST=0; FORCE_REDRAW=0
            else
                local_i=0
                for line in "${CUR[@]}"; do
                    if [ "$line" != "${PREV[local_i]:-}" ]; then
                        printf '\033[%d;1H\033[2K%s' "$(( local_i + 1 ))" "$line"   # satıra git, temizle, yaz
                    fi
                    local_i=$(( local_i + 1 ))
                done
                # önceki kare daha uzunsa artık satırları sil
                for (( j = ${#CUR[@]}; j < ${#PREV[@]}; j++ )); do
                    printf '\033[%d;1H\033[2K' "$(( j + 1 ))"
                done
                printf '\033[%d;1H' "${#CUR[@]}"
            fi
            rows="$(tput lines 2>/dev/null || echo 40)"
            [ "${#CUR[@]}" -ge "$rows" ] && FIRST=1    # sığmıyorsa tam çiz (kaydırma önlenir)
            PREV=("${CUR[@]}")
            FRAME=$(( FRAME + 1 ))
            LAST_MS=$(( $(date +%s%N) / 1000000 - frame_ms ))
            # 1 sn kadans: render süresi (cpu_sample 1 sn bekler) düşülür
            spent=$(( $(date +%s%N) / 1000000 - frame_ms ))
            wait_ms=$(( INTERVAL * 1000 - spent ))
            [ "$wait_ms" -lt 200 ] && wait_ms=200
            awk -v ms="$wait_ms" 'BEGIN{ printf "%.2f", ms/1000 }' | xargs sleep
        done
    else
        # boru/log'a yazılıyorsa ANSI yok: düz aralıklı çıktı
        trap 'exit 0' INT
        while :; do
            render; FRAME=$(( ${FRAME:-0} + 1 ))
            sleep "$INTERVAL"
        done
    fi
else
    render
fi
