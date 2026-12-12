#!/usr/bin/env bash
# ============================================================================
# install.sh — Installer OpenCode for Termux (native bionic build)
#
# Repo panduan : https://github.com/keika-sy/install-opencode-termux
# Build upstream: https://github.com/Hope2333/opencode-termux
#
# Versi bawaan (batch terbaru tiap generasi saat script ini ditulis):
#   - OpenCode v2 : 2.3.2    (paket: opencode,  release Push261128)
#   - OpenCode v1 : 1.19.5-3 (paket: opencode1, release Push261128)
# Per generasi tag-nya bisa berbeda — versi terbaru tiap generasi tidak
# selalu berada di release yang sama (saat ini kebetulan sama-sama di
# Push261128). Akhiran "-3" adalah nomor revisi build Debian: build
# perbaikan upstream terbit sebagai revisi dari versi yang sama, dan
# revisi selalu dianggap lebih baru dari versi polosnya.
#
# Contoh pemakaian:
#   bash install.sh                 # menu interaktif (bila di terminal)
#   bash install.sh --v2            # pasang v2 langsung, tanpa menu
#   bash install.sh --v1            # pasang v1 saja
#   bash install.sh --both          # pasang v1 + v2 berdampingan
#   bash install.sh --version 2.0.27 --tag Push261013
#   bash install.sh --check-update  # cek versi terbaru di upstream
#   bash install.sh --update        # perbarui paket terpasang ke versi terbaru
#   bash install.sh --uninstall v2  # copot pemasangan
#   bash install.sh --wipe-data     # hapus SEMUA data & konfigurasi (reset total)
#
# One-liner:
#   curl -fsSL https://raw.githubusercontent.com/keika-sy/install-opencode-termux/main/install.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/keika-sy/install-opencode-termux/main/install.sh | bash -s -- --v1
# ============================================================================

set -euo pipefail

# --- Konfigurasi bawaan ------------------------------------------------------
V2_VERSION="2.3.2"
V1_VERSION="1.19.5-3"
V2_TAG="Push261128"
V1_TAG="Push261128"
UPSTREAM="Hope2333/opencode-termux"
# --tag / $OPENCODE_TAG menimpa tag untuk SEMUA generasi sekaligus.
TAG_OVERRIDE=0
RELEASE_TAG=""
if [ -n "${OPENCODE_TAG:-}" ]; then
  RELEASE_TAG="$OPENCODE_TAG"; TAG_OVERRIDE=1
fi

# Tag efektif untuk satu generasi (memperhitungkan --tag override)
gen_tag() {
  if [ "$TAG_OVERRIDE" -eq 1 ]; then
    printf '%s' "$RELEASE_TAG"
  elif [ "$1" = "v2" ]; then
    printf '%s' "$V2_TAG"
  else
    printf '%s' "$V1_TAG"
  fi
}

# --- Opsi (diisi dari argumen) ------------------------------------------------
TARGET="v2"            # v2 | v1 | both
CUSTOM_VERSION=""
UNINSTALL=""
MODE=""                # check | update | wipe | menu
NO_VERIFY=0
FORCE_CONFLICTS=0
KEEP_FILE=0

# --- Utilitas tampilan ---------------------------------------------------------
if [ -t 1 ]; then
  C_RESET='\033[0m'; C_BOLD='\033[1m'; C_GREEN='\033[32m'; C_RED='\033[31m'; C_YELLOW='\033[33m'; C_CYAN='\033[36m'
else
  C_RESET=''; C_BOLD=''; C_GREEN=''; C_RED=''; C_YELLOW=''; C_CYAN=''
fi
info()  { printf "${C_CYAN}[INFO]${C_RESET} %s\n" "$*"; }
ok()    { printf "${C_GREEN}[ OK ]${C_RESET} %s\n" "$*"; }
warn()  { printf "${C_YELLOW}[WARN]${C_RESET} %s\n" "$*"; }
die()   { printf "${C_RED}[ERROR]${C_RESET} %s\n" "$*" >&2; exit 1; }

# --- Progress unduhan ---------------------------------------------------------
# Gaya: spinner braille + bar ▓░ + persen + ukuran + waktu berjalan + ETA (±).
# Dipakai untuk unduhan daftar release (API) dan file .deb.
SPIN_FRAMES=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
DL_ARGS=()

fmt_size() {
  local b="${1:-0}"
  if [ "$b" -ge 1048576 ]; then
    printf '%d.%dMB' $(( b / 1048576 )) $(( (b % 1048576) * 10 / 1048576 ))
  elif [ "$b" -ge 1024 ]; then
    printf '%dKB' $(( b / 1024 ))
  else
    printf '%dB' "$b"
  fi
}

# dl_progress <url> <outfile> <label> <total_bytes (0 = tidak diketahui)>
# Argumen curl tambahan diambil dari array DL_ARGS. Mengembalikan exit code curl.
# Bar hanya digambar bila stderr adalah terminal (di pipe/log tetap diam), dan
# lebarnya MENYESUAIKAN lebar terminal saat itu juga: bar menyusut, label
# terpotong (…), segmen ETA dibuang — supaya tidak pernah wrap di layar sempit.
dl_progress() {
  local url="$1" out="$2" label="$3" total="${4:-0}"
  local start=$SECONDS elapsed=0 done=0 pct=0 eta=0 i=0
  local frame pid rc cols line suffix bar lbl lbl_max bar_w filled empty sz
  : > "$out" 2>/dev/null || true
  curl -fsSL "${DL_ARGS[@]}" -o "$out" "$url" &
  pid=$!
  if [ -t 2 ]; then
    while kill -0 "$pid" 2>/dev/null; do
      done=$(stat -c %s "$out" 2>/dev/null || echo 0)
      elapsed=$(( SECONDS - start )); [ "$elapsed" -lt 1 ] && elapsed=1
      frame="${SPIN_FRAMES[$(( i % 10 ))]}"; i=$(( i + 1 ))
      cols=$(tput cols 2>/dev/null)
      case "$cols" in ''|*[!0-9]*)
        sz=$(stty size </dev/stderr 2>/dev/null); cols="${sz##* }" ;;
      esac
      case "$cols" in ''|*[!0-9]*) cols="${COLUMNS:-80}" ;; esac
      lbl="$label"
      if [ "$total" -gt 0 ]; then
        pct=$(( done * 100 / total )); [ "$pct" -gt 100 ] && pct=100
        if [ "$pct" -gt 0 ]; then eta=$(( elapsed * (100 - pct) / pct )); else eta=0; fi
        suffix=$(printf ' %3d%% • %s/%s • %ds • ETA ±%ds' "$pct" "$(fmt_size "$done")" "$(fmt_size "$total")" "$elapsed" "$eta")
        bar_w=20
        lbl_max=$(( cols - ${#suffix} - 5 - bar_w ))
        if [ "$lbl_max" -lt 8 ]; then bar_w=10; lbl_max=$(( cols - ${#suffix} - 5 - bar_w )); fi
        if [ "$lbl_max" -lt 8 ]; then
          # Layar sangat sempit: buang segmen waktu/ETA dari suffix.
          suffix=$(printf ' %3d%% • %s/%s' "$pct" "$(fmt_size "$done")" "$(fmt_size "$total")")
          lbl_max=$(( cols - ${#suffix} - 5 - bar_w ))
        fi
        if [ "$lbl_max" -lt 4 ]; then
          # Layar ekstrem sempit: suffix tinggal persen saja, bar lebih pendek.
          suffix=$(printf ' %3d%%' "$pct")
          bar_w=10; lbl_max=$(( cols - ${#suffix} - 5 - bar_w ))
          if [ "$lbl_max" -lt 4 ]; then
            bar_w=6; lbl_max=$(( cols - ${#suffix} - 5 - bar_w ))
          fi
        fi
        [ "$lbl_max" -lt 4 ] && lbl_max=4
        if [ "${#lbl}" -gt "$lbl_max" ]; then lbl="${lbl:0:$(( lbl_max - 1 ))}…"; fi
        filled=$(( pct * bar_w / 100 )); empty=$(( bar_w - filled ))
        bar=""
        [ "$filled" -gt 0 ] && bar="$(printf '▓%.0s' $(seq 1 "$filled"))"
        [ "$empty" -gt 0 ] && bar="${bar}$(printf '░%.0s' $(seq 1 "$empty"))"
        line="${frame} ${lbl} [${bar}]${suffix}"
      else
        suffix=$(printf ' • %s • %ds' "$(fmt_size "$done")" "$elapsed")
        lbl_max=$(( cols - ${#suffix} - 2 ))
        [ "$lbl_max" -lt 4 ] && lbl_max=4
        if [ "${#lbl}" -gt "$lbl_max" ]; then lbl="${lbl:0:$(( lbl_max - 1 ))}…"; fi
        line="${frame} ${lbl}${suffix}"
      fi
      printf '\r%s\033[K' "$line" >&2
      sleep 0.15
    done
    printf '\r\033[K' >&2
  fi
  wait "$pid"; rc=$?
  return $rc
}

usage() {
  cat <<'EOF'
Installer OpenCode for Termux (native bionic build)

Script ini memasang OpenCode di Termux dari paket .deb resmi upstream
Hope2333/opencode-termux: unduh -> verifikasi SHA256 -> pasang (dpkg).
Tidak butuh root, tidak butuh proot/glibc.

Pemakaian: bash install.sh [opsi]

Mode:
  (tanpa opsi)          Di terminal: tampilkan menu interaktif.
                        Tanpa terminal (pipe/CI): pasang v2 versi terbaru.
  --menu                Tampilkan menu interaktif (pilih aksi dengan angka)
  --check-update        Cek versi terbaru di upstream dan bandingkan
                        dengan versi yang terpasang (tidak memasang apa pun)
  --update              Perbarui paket yang terpasang ke versi terbaru
  --uninstall <target>  Copot paket: v1 | v2 | all
                        (data & konfigurasi di ~/.config TIDAK ikut terhapus)
  --wipe-data           Hapus SEMUA data & konfigurasi kedua generasi
                        (login, riwayat sesi, cache — reset total).
                        Paket program TIDAK ikut dicopot. Butuh konfirmasi
                        mengetik 'hapus' di terminal.
  -h, --help            Tampilkan bantuan ini

Pilihan versi (mode pasang):
  --v2                  Pasang OpenCode v2 saja (bawaan)
  --v1                  Pasang OpenCode v1 saja (+ symlink 'opencode')
  --both                Pasang v1 + v2 berdampingan ('opencode' = v2,
                        'opencode1' = v1; v1 dipasang --force-conflicts)
  --version <versi>     Pasang versi tertentu, contoh: --version 2.0.27
                        (generasi mengikuti awalan versi: 1.x -> v1, 2.x -> v2;
                        tentukan juga --tag bila versi itu bukan versi bawaan)
  --tag <tag>           Paksa satu tag release upstream untuk semua generasi
                        (bawaan: per generasi — saat ini sama-sama Push261128)

Opsi lanjutan:
  --no-verify           Lewati verifikasi SHA256 (tidak disarankan; bawaan:
                        checksum .deb selalu dicocokkan dengan SHA256SUMS.txt
                        resmi dan pemasangan dibatalkan bila tidak cocok)
  --force-conflicts     Teruskan --force-conflicts ke dpkg (dipakai bila
                        muncul error "conflicts with" antar-generasi)
  --keep                Simpan file .deb hasil unduhan di folder saat ini
                        (bawaan: file unduhan dihapus setelah terpasang)

Variabel lingkungan:
  OPENCODE_TAG          Sama seperti --tag (dipaksa untuk semua generasi)
  OPENCODE_NO_MENU      Isi dengan nilai apa pun (mis. 1) untuk mematikan
                        menu interaktif otomatis saat tanpa argumen

Contoh:
  bash install.sh                       # pasang v2 terbaru
  bash install.sh --v1                  # pasang v1 terbaru saja
  bash install.sh --both                # v1 + v2 berdampingan
  bash install.sh --version 2.0.27 --tag Push261013
  bash install.sh --check-update        # ada update atau tidak?
  bash install.sh --update              # pasang update-nya
  bash install.sh --uninstall all       # copot semua
  bash install.sh --wipe-data           # hapus semua data (reset total)

Cara penentuan versi:
  Tanpa --version/--tag, script SELALU mengambil versi terbaru tiap
  generasi dari GitHub API (mode auto) — lengkap dengan tag release-nya,
  karena versi terbaru tiap generasi tidak selalu berada di release yang
  sama. Versi cadangan di dalam script (v2 2.3.2, v1 1.19.5-3) hanya dipakai bila API
  tidak terjangkau. Opsi --tag menonaktifkan mode auto.
EOF
}

# --- Baca argumen ---------------------------------------------------------------
ARGC_ORIG=$#
while [ $# -gt 0 ]; do
  case "$1" in
    --v2)   TARGET="v2" ;;
    --v1)   TARGET="v1" ;;
    --both) TARGET="both" ;;
    --version)
      [ $# -ge 2 ] || die "--version butuh nilai, contoh: --version 2.3.2"
      CUSTOM_VERSION="$2"; shift ;;
    --tag)
      [ $# -ge 2 ] || die "--tag butuh nilai, contoh: --tag Push261128"
      RELEASE_TAG="$2"; TAG_OVERRIDE=1; shift ;;
    --no-verify)       NO_VERIFY=1 ;;
    --force-conflicts) FORCE_CONFLICTS=1 ;;
    --keep)            KEEP_FILE=1 ;;
    --check-update)    MODE="check" ;;
    --update)          MODE="update" ;;
    --wipe-data)       MODE="wipe" ;;
    --menu)            MODE="menu" ;;
    --uninstall)
      [ $# -ge 2 ] || die "--uninstall butuh nilai: v1 | v2 | all"
      UNINSTALL="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Opsi tidak dikenal: $1 (lihat --help)" ;;
  esac
  shift
done

# Tag dari --tag/$OPENCODE_TAG masuk ke URL unduhan: validasi formatnya
# sejak awal supaya salah ketik ketahuan sebelum apa pun diunduh.
if [ "$TAG_OVERRIDE" -eq 1 ] && ! printf '%s' "$RELEASE_TAG" | grep -qE '^[A-Za-z0-9][A-Za-z0-9._-]*$'; then
  die "Format tag tidak dikenal: $RELEASE_TAG (contoh yang benar: Push261128)"
fi

# --- Pemeriksaan lingkungan -------------------------------------------------------
check_env() {
  # Termux?
  if [ -z "${PREFIX:-}" ] && [ -z "${TERMUX_VERSION:-}" ]; then
    warn "Variabel PREFIX/TERMUX_VERSION tidak ditemukan — script ini dibuat untuk Termux."
  fi
  PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"

  # Arsitektur
  local arch
  arch="$(uname -m)"
  [ "$arch" = "aarch64" ] || die "Arsitektur tidak didukung: $arch (paket ini hanya untuk aarch64)."

  # dpkg wajib ada
  command -v dpkg >/dev/null 2>&1 || die "dpkg tidak ditemukan. Script ini hanya untuk Termux berbasis apt/dpkg."

  # curl: pasang otomatis bila belum ada dan pkg tersedia
  if ! command -v curl >/dev/null 2>&1; then
    if command -v pkg >/dev/null 2>&1; then
      info "curl belum terpasang, memasang curl..."
      pkg install -y curl
    else
      die "curl tidak ditemukan dan pkg tidak tersedia untuk memasangnya."
    fi
  fi

  # sha256sum (bagian dari coreutils, normalnya selalu ada di Termux)
  if [ "$NO_VERIFY" -eq 0 ] && ! command -v sha256sum >/dev/null 2>&1; then
    warn "sha256sum tidak ditemukan — verifikasi SHA256 dilewati."
    NO_VERIFY=1
  fi
}

# --- Uninstall ---------------------------------------------------------------------
do_uninstall() {
  case "$UNINSTALL" in
    v1|v2|all) ;;
    *) die "--uninstall tidak dikenal: $UNINSTALL (pilihan: v1 | v2 | all)" ;;
  esac
  if [ "$UNINSTALL" = "v1" ] || [ "$UNINSTALL" = "all" ]; then
    info "Mencopot paket opencode1 (v1)..."
    dpkg -r opencode1 || warn "Paket opencode1 tidak terpasang / gagal dicopot."
    # Hapus symlink 'opencode' HANYA bila ia menunjuk ke opencode1
    if [ -L "$PREFIX/bin/opencode" ] && [ "$(readlink "$PREFIX/bin/opencode" 2>/dev/null || true)" = "$PREFIX/bin/opencode1" ]; then
      rm -f "$PREFIX/bin/opencode"
      info "Symlink opencode -> opencode1 dihapus."
    fi
  fi
  if [ "$UNINSTALL" = "v2" ] || [ "$UNINSTALL" = "all" ]; then
    info "Mencopot paket opencode (v2)..."
    dpkg -r opencode || warn "Paket opencode tidak terpasang / gagal dicopot."
  fi
  ok "Paket sudah dicopot."
  info "Catatan: data & konfigurasi TIDAK ikut terhapus (~/.config/opencode dan ~/.config/opencode1 tetap ada). Kalau mau bersih total, jalankan: bash install.sh --wipe-data"
  exit 0
}

# --- Hapus data (reset total) ---------------------------------------------------------
# Menghapus data & konfigurasi KEDUA generasi dari keempat lokasi XDG:
# config, data (di sinilah login auth.json + riwayat sesi tinggal),
# state, dan cache. Paket program TIDAK ikut dicopot — itu urusan
# --uninstall. Karena tidak bisa dibatalkan, wajib konfirmasi mengetik
# 'hapus' lewat terminal (/dev/tty, pola yang sama seperti menu).
do_wipe_data() {
  local bases names b n d ans
  local found=()
  bases=("${XDG_CONFIG_HOME:-$HOME/.config}" "${XDG_DATA_HOME:-$HOME/.local/share}" \
         "${XDG_STATE_HOME:-$HOME/.local/state}" "${XDG_CACHE_HOME:-$HOME/.cache}")
  names=("opencode" "opencode1")
  for b in "${bases[@]}"; do
    for n in "${names[@]}"; do
      [ -e "$b/$n" ] && found+=("$b/$n")
    done
  done
  if [ "${#found[@]}" -eq 0 ]; then
    info "Tidak ada folder data OpenCode yang ditemukan — tidak ada yang dihapus."
    exit 0
  fi
  warn "Folder berikut akan DIHAPUS PERMANEN (login, riwayat sesi, konfigurasi — kedua generasi):"
  for d in "${found[@]}"; do printf '  - %s\n' "$d"; done
  echo
  warn "Paket program tidak ikut dicopot; yang dihapus hanya datanya."
  if ( exec 9<>/dev/tty ) 2>/dev/null; then
    printf "Ketik 'hapus' untuk melanjutkan: "
    IFS= read -r ans < /dev/tty || ans=""
  else
    die "Penghapusan data butuh konfirmasi lewat terminal. Jalankan script ini langsung dari Termux."
  fi
  if [ "$ans" != "hapus" ]; then
    info "Dibatalkan — tidak ada yang dihapus."
    exit 0
  fi
  for d in "${found[@]}"; do rm -rf "$d"; done
  ok "Semua data OpenCode sudah dihapus. Jalankan 'opencode' untuk mulai dari nol (login ulang)."
  exit 0
}

# --- Cek update ----------------------------------------------------------------------
API_URL="https://api.github.com/repos/${UPSTREAM}/releases?per_page=20"
LATEST_V2_VER=""; LATEST_V2_TAG=""
LATEST_V1_VER=""; LATEST_V1_TAG=""

# is_newer A B -> sukses (0) bila A lebih baru dari B
is_newer() {
  [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | tail -n 1)" = "$1" ]
}

# Ambil versi terbaru per generasi dari daftar release di GitHub API.
# SENGAJA tidak memakai endpoint /releases/latest: upstream menandainya ke
# batch lama karena batch-batch baru berstatus prerelease, jadi daftar
# releases (termasuk prerelease) dipindai dan versi tertinggi per generasi
# diambil beserta tag release tempat file itu berada.
fetch_latest() {
  local tmpjson line tag ver attempt fetched=0
  tmpjson="$(mktemp "${TMPDIR:-/tmp}/opencode-releases.XXXXXX")" || return 1
  info "Menghubungi GitHub API untuk daftar release ${UPSTREAM}..."
  # Unduh ke file dengan progress bar + timeout tegas: payload JSON ini
  # besar (±1-2MB) — mengunduhnya diam-diam ke variabel tanpa timeout
  # membuat script terlihat hang selamanya bila koneksi stall.
  # GitHub juga kadang membalas 403 sesaat (rate limit IP bersama/NAT),
  # jadi dicoba sampai 3x sebelum menyerah.
  for attempt in 1 2 3; do
    if [ "$attempt" -gt 1 ]; then
      info "Percobaan ${attempt}/3..."
      sleep 3
    fi
    DL_ARGS=(--connect-timeout 15 --max-time 90 -H 'Accept: application/vnd.github+json')
    if dl_progress "$API_URL" "$tmpjson" "Daftar releases" 0; then
      fetched=1; break
    fi
  done
  if [ "$fetched" -ne 1 ] || [ ! -s "$tmpjson" ]; then
    rm -f "$tmpjson"; return 1
  fi
  tag=""
  # PENTING: hanya baris "name" aset yang dipercaya — teks body release
  # juga menyebut nama file .deb versi lain dan bisa mengotori tag-nya.
  # Pola versi juga menerima akhiran revisi Debian ("-2" dst): build
  # perbaikan upstream terbit sebagai revisi dari versi yang sama dan
  # harus menang atas versi polosnya (is_newer memakai sort -V, yang
  # memang mengurutkan 2.2.5-2 di atas 2.2.5). Aset "opencode-wrapper_*"
  # SENGAJA tidak dicocokkan — itu varian lain, bukan paket native ini.
  while IFS= read -r line; do
    case "$line" in
      *'"tag_name": '*)
        tag="$(printf '%s' "$line" | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p')" ;;
      *'"name": "opencode1_'*_aarch64.deb*)
        ver="$(printf '%s' "$line" | sed -n 's/.*"name": "opencode1_\([0-9][0-9.]*\(-[0-9][0-9]*\)\?\)_aarch64\.deb.*/\1/p')"
        if [ -n "$ver" ] && { [ -z "$LATEST_V1_VER" ] || is_newer "$ver" "$LATEST_V1_VER"; }; then
          LATEST_V1_VER="$ver"; LATEST_V1_TAG="$tag"
        fi ;;
      *'"name": "opencode_'*_aarch64.deb*)
        ver="$(printf '%s' "$line" | sed -n 's/.*"name": "opencode_\([0-9][0-9.]*\(-[0-9][0-9]*\)\?\)_aarch64\.deb.*/\1/p')"
        if [ -n "$ver" ] && { [ -z "$LATEST_V2_VER" ] || is_newer "$ver" "$LATEST_V2_VER"; }; then
          LATEST_V2_VER="$ver"; LATEST_V2_TAG="$tag"
        fi ;;
    esac
  done < "$tmpjson"
  rm -f "$tmpjson"
  # Sukses parsial itu cukup: bila satu generasi tidak ditemukan di daftar
  # releases (mis. jatuh dari halaman pertama, atau upstream berhenti
  # menerbitkan .deb generasi itu), generasi satunya tetap dipakai dan
  # yang hilang jatuh ke pin script — bukan gagal total.
  [ -n "$LATEST_V2_VER" ] || [ -n "$LATEST_V1_VER" ]
}

# Versi paket yang terpasang untuk satu generasi (kosong bila tidak terpasang)
installed_version() {
  local gen="$1" pkg bin ver=""
  if [ "$gen" = "v2" ]; then pkg="opencode"; bin="opencode"; else pkg="opencode1"; bin="opencode1"; fi
  if command -v dpkg-query >/dev/null 2>&1; then
    ver="$(dpkg-query -W -f='${Version}' "$pkg" 2>/dev/null || true)"
  fi
  if [ -z "$ver" ] && command -v "$bin" >/dev/null 2>&1; then
    ver="$("$bin" --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+(-[0-9]+)?' | head -n 1 || true)"
  fi
  printf '%s' "$ver"
}

# Laporan status satu generasi: 0 = ada update, 1 = tidak ada / belum terpasang.
# Sekaligus mengisi CHK_STATE: update | terbaru | belum (dipakai ringkasan akhir).
CHK_STATE=""
check_one() {
  local gen="$1" hver="$2" htag="$3" cur
  cur="$(installed_version "$gen")"
  if [ -z "$hver" ]; then
    printf '  %-4s : %s — versi terbaru tidak ditemukan di daftar release upstream\n' "$gen" "${cur:-belum terpasang}"
    CHK_STATE="belum"
    [ -n "$cur" ] && CHK_STATE="terbaru"
    return 1
  fi
  if [ -z "$cur" ]; then
    printf '  %-4s : belum terpasang — versi terbaru %s (release %s)\n' "$gen" "$hver" "$htag"
    CHK_STATE="belum"
    return 1
  fi
  if is_newer "$hver" "$cur"; then
    printf '  %-4s : %s -> %s (release %s) — UPDATE TERSEDIA\n' "$gen" "$cur" "$hver" "$htag"
    CHK_STATE="update"
    return 0
  fi
  if is_newer "$cur" "$hver"; then
    printf '  %-4s : %s — lebih baru dari versi upstream terakhir (%s)\n' "$gen" "$cur" "$hver"
    CHK_STATE="terbaru"
    return 1
  fi
  printf '  %-4s : %s — sudah versi terbaru\n' "$gen" "$cur"
  CHK_STATE="terbaru"
  return 1
}

do_check_update() {
  fetch_latest || die "Tidak bisa menghubungi GitHub API setelah 3 percobaan — cek koneksi internet kamu. Info versi cadangan bawaan script: v2 $V2_VERSION ($V2_TAG), v1 $V1_VERSION ($V1_TAG)."
  echo "Hasil pengecekan — versi terpasang dibandingkan versi terbaru upstream:"
  local ada_update=0 ada_terpasang=0
  check_one "v2" "$LATEST_V2_VER" "$LATEST_V2_TAG" || true
  [ "$CHK_STATE" = "update" ] && ada_update=1
  [ "$CHK_STATE" != "belum" ] && ada_terpasang=1
  check_one "v1" "$LATEST_V1_VER" "$LATEST_V1_TAG" || true
  [ "$CHK_STATE" = "update" ] && ada_update=1
  [ "$CHK_STATE" != "belum" ] && ada_terpasang=1
  echo
  if [ "$ada_update" -eq 1 ]; then
    info "Ada update tersedia. Pasang dengan: bash install.sh --update"
  elif [ "$ada_terpasang" -eq 1 ]; then
    ok "Semua generasi yang terpasang sudah versi terbaru."
  else
    info "Belum ada OpenCode yang terpasang. Pasang dengan: bash install.sh"
  fi
  exit 0
}

do_update() {
  fetch_latest || die "Tidak bisa menghubungi GitHub API setelah 3 percobaan — update dibatalkan, cek koneksi internet kamu."
  local updated=0 any=0 cur
  cur="$(installed_version "v2")"
  if [ -n "$cur" ]; then
    any=1
    if [ -z "$LATEST_V2_VER" ]; then
      warn "v2 terpasang ($cur), tapi versi terbaru v2 tidak ditemukan di daftar release — dilewati."
    elif is_newer "$LATEST_V2_VER" "$cur"; then
      info "Memperbarui v2: $cur -> $LATEST_V2_VER (release $LATEST_V2_TAG)."
      install_one "v2" "$LATEST_V2_VER" "" "$LATEST_V2_TAG"
      updated=1
    else
      ok "v2 sudah versi terbaru ($cur)."
    fi
  fi
  cur="$(installed_version "v1")"
  if [ -n "$cur" ]; then
    any=1
    if [ -z "$LATEST_V1_VER" ]; then
      warn "v1 terpasang ($cur), tapi versi terbaru v1 tidak ditemukan di daftar release — dilewati."
    elif is_newer "$LATEST_V1_VER" "$cur"; then
      info "Memperbarui v1: $cur -> $LATEST_V1_VER (release $LATEST_V1_TAG)."
      # Symlink 'opencode' hanya dipertahankan bila v2 tidak terpasang.
      if [ -z "$(installed_version "v2")" ]; then
        install_one "v1" "$LATEST_V1_VER" "symlink" "$LATEST_V1_TAG"
      else
        install_one "v1" "$LATEST_V1_VER" "" "$LATEST_V1_TAG"
      fi
      updated=1
    else
      ok "v1 sudah versi terbaru ($cur)."
    fi
  fi
  [ "$any" -eq 1 ] || die "Tidak ada paket opencode/opencode1 yang terpasang. Pasang dulu dengan: bash install.sh"
  if [ "$updated" -eq 1 ]; then
    ok "Update selesai."
  else
    ok "Semua paket sudah versi terbaru — tidak ada yang diperbarui."
  fi
  exit 0
}

# --- Pasang satu generasi ------------------------------------------------------------
# $1 = generasi (v1|v2)   $2 = versi   $3 = "symlink" bila v1 perlu alias opencode
# $4 = tag release (opsional; bawaan: tag efektif generasi itu)
install_one() {
  local gen="$1" version="$2" make_symlink="${3:-}" tag="${4:-}"
  local pkg file url sums_url workdir total
  if [ "$gen" = "v2" ]; then pkg="opencode"; else pkg="opencode1"; fi
  [ -n "$tag" ] || tag="$(gen_tag "$gen")"
  # Tag masuk ke URL unduhan: tolak karakter di luar pola tag release
  # (menangkap --tag/$OPENCODE_TAG yang salah ketik atau ber-"../").
  if ! printf '%s' "$tag" | grep -qE '^[A-Za-z0-9][A-Za-z0-9._-]*$'; then
    die "Format tag tidak dikenal: $tag (contoh yang benar: Push261128)"
  fi
  file="${pkg}_${version}_aarch64.deb"
  url="https://github.com/${UPSTREAM}/releases/download/${tag}/${file}"
  sums_url="https://github.com/${UPSTREAM}/releases/download/${tag}/SHA256SUMS.txt"

  workdir="$(mktemp -d "${TMPDIR:-/tmp}/opencode-install.XXXXXX")"
  # shellcheck disable=SC2064  # $workdir memang harus diekspansi sekarang
  trap "rm -rf '$workdir'" EXIT

  if [ "$NO_VERIFY" -eq 1 ]; then
    info "Target pemasangan: paket ${pkg} versi ${version} (generasi ${gen}, release ${tag}) — verifikasi SHA256 dilewati."
  else
    info "Target pemasangan: paket ${pkg} versi ${version} (generasi ${gen}, release ${tag}) — verifikasi SHA256 aktif."
  fi
  info "Mengunduh ${file} (release ${tag})..."
  total=$(curl -sIL --connect-timeout 20 "$url" 2>/dev/null | grep -i '^content-length:' | tail -n 1 | tr -dc '0-9' || true)
  DL_ARGS=(--retry 3 --connect-timeout 20)
  if ! dl_progress "$url" "$workdir/$file" "$file" "${total:-0}"; then
    if [ -n "$CUSTOM_VERSION" ] && [ "$TAG_OVERRIDE" -eq 0 ]; then
      die "Unduhan gagal: $url — versi $CUSTOM_VERSION mungkin berada di release lain; tentukan juga --tag <tag release-nya> (lihat daftar release upstream), atau cek koneksi internet kamu."
    fi
    die "Unduhan gagal: $url — cek koneksi internet kamu, lalu jalankan ulang script ini."
  fi

  if [ "$NO_VERIFY" -eq 0 ]; then
    info "Memverifikasi SHA256..."
    curl -fsSL --retry 3 --connect-timeout 20 -o "$workdir/SHA256SUMS.txt" "$sums_url" \
      || die "Gagal mengunduh SHA256SUMS.txt dari release ${tag}."
    # Format entri SHA256SUMS.txt berbeda-beda antar-release: ada yang
    # polos ("<sum>  opencode_....deb"), ada yang berawalan "./" atau
    # berprefix folder ("packing/.../opencode_....deb"). Jadi entri dicari
    # berdasarkan nama file saja (bidang terakhir, awalan jalurnya dibuang),
    # lalu baris cek ditulis ulang memakai nama file polos.
    sum="$(awk -v f="$file" '{ p=$NF; sub(/.*\//, "", p); if (p == f) { print $1; exit } }' "$workdir/SHA256SUMS.txt")"
    if [ -n "$sum" ]; then
      printf '%s  %s\n' "$sum" "$file" > "$workdir/check.txt"
      ( cd "$workdir" && sha256sum -c check.txt ) \
        || die "SHA256 TIDAK cocok untuk $file — pemasangan dibatalkan. File kemungkinan korup saat diunduh; jalankan ulang script untuk mengunduh ulang."
      ok "SHA256 cocok."
    else
      die "$file tidak ditemukan di SHA256SUMS.txt release ${tag} — pemasangan dibatalkan (atau pakai --no-verify)."
    fi
  else
    warn "Verifikasi SHA256 dilewati (--no-verify)."
  fi

  info "Memasang paket ${pkg} ${version}..."
  if [ "$FORCE_CONFLICTS" -eq 1 ]; then
    dpkg -i --force-conflicts "$workdir/$file"
  else
    dpkg -i "$workdir/$file" \
      || die "dpkg gagal. Kalau muncul konflik antar-generasi (\"conflicts with\"), coba lagi dengan --force-conflicts."
  fi

  if [ "$KEEP_FILE" -eq 1 ]; then
    if cp -f "$workdir/$file" "./$file" 2>/dev/null; then
      info "File .deb disimpan di: $(pwd)/$file"
    else
      warn "Pemasangan berhasil, tapi file .deb gagal disimpan ke folder saat ini (tidak bisa ditulis?) — lewati saja."
    fi
  fi

  rm -rf "$workdir"
  trap - EXIT

  if [ "$gen" = "v1" ] && [ "$make_symlink" = "symlink" ]; then
    ln -sf "$PREFIX/bin/opencode1" "$PREFIX/bin/opencode"
    info "Symlink dibuat: opencode -> opencode1."
  fi

  ok "${pkg} ${version} terpasang."
}

# --- Main --------------------------------------------------------------------------------
printf "${C_BOLD}OpenCode for Termux — Installer${C_RESET}\n"
printf "Upstream: %s | v2 %s (%s) | v1 %s (%s)\n" \
  "$UPSTREAM" "$V2_VERSION" "$(gen_tag v2)" "$V1_VERSION" "$(gen_tag v1)"
printf "Panduan lengkap: https://github.com/keika-sy/install-opencode-termux\n\n"

check_env

if [ -n "$UNINSTALL" ]; then
  [ -z "$MODE" ] || warn "Opsi --uninstall dijalankan lebih dulu; opsi mode lain (--menu/--check-update/--update/--wipe-data) diabaikan."
  do_uninstall
fi

if [ "$MODE" = "check" ]; then
  do_check_update
fi

if [ "$MODE" = "update" ]; then
  do_update
fi

if [ "$MODE" = "wipe" ]; then
  do_wipe_data
fi

# --- Alur pemasangan (dipakai jalur CLI maupun menu interaktif) ---------------------
do_install() {
# Tentukan versi final per generasi
v2_ver="$V2_VERSION"; v2_tag=""
v1_ver="$V1_VERSION"; v1_tag=""
if [ -n "$CUSTOM_VERSION" ]; then
  # Format ketat: nilai ini masuk ke nama file dan URL unduhan, jadi
  # karakter di luar pola versi (termasuk "../") ditolak di sini.
  if ! printf '%s' "$CUSTOM_VERSION" | grep -qE '^[12]\.[0-9]+\.[0-9]+(-[0-9]+)?$'; then
    die "Format versi tidak dikenal: $CUSTOM_VERSION (contoh yang benar: 2.3.2 atau 1.19.5-3)"
  fi
  case "$CUSTOM_VERSION" in
    1.*) v1_ver="$CUSTOM_VERSION"; [ "$TARGET" = "both" ] || TARGET="v1"
         # Mode both: --tag hanya berlaku untuk generasi versi kustom ini;
         # generasi satunya memakai pin + tag pin-nya sendiri.
         [ "$TARGET" = "both" ] && v2_tag="$V2_TAG" ;;
    2.*) v2_ver="$CUSTOM_VERSION"; [ "$TARGET" = "both" ] || TARGET="v2"
         [ "$TARGET" = "both" ] && v1_tag="$V1_TAG" ;;
  esac
  case "$CUSTOM_VERSION" in 1.*) _cust_gen="v1" ;; *) _cust_gen="v2" ;; esac
  info "Versi kustom diminta: $CUSTOM_VERSION (tag: $(gen_tag "$_cust_gen"))."
elif [ "$TAG_OVERRIDE" -eq 1 ]; then
  info "Tag dipaksa via --tag/\$OPENCODE_TAG: memakai versi cadangan bawaan script."
else
  # Mode AUTO (bawaan): selalu ambil versi terbaru dari GitHub API.
  # Pin di script hanya jadi cadangan bila API tidak terjangkau.
  if fetch_latest; then
    if [ -n "$LATEST_V2_VER" ]; then
      v2_ver="$LATEST_V2_VER"; v2_tag="$LATEST_V2_TAG"
    else
      warn "Versi terbaru v2 tidak ditemukan di daftar release — memakai versi cadangan script (v2 $v2_ver)."
    fi
    if [ -n "$LATEST_V1_VER" ]; then
      v1_ver="$LATEST_V1_VER"; v1_tag="$LATEST_V1_TAG"
    else
      warn "Versi terbaru v1 tidak ditemukan di daftar release — memakai versi cadangan script (v1 $v1_ver)."
    fi
    info "Mode otomatis: versi terbaru upstream — v2 $v2_ver (${v2_tag:-$V2_TAG}), v1 $v1_ver (${v1_tag:-$V1_TAG})."
  else
    warn "GitHub API tidak terjangkau — memakai versi cadangan bawaan script (v2 $v2_ver, v1 $v1_ver)."
  fi
fi

case "$TARGET" in
  v2)   install_one "v2" "$v2_ver" "" "$v2_tag" ;;
  v1)   install_one "v1" "$v1_ver" "symlink" "$v1_tag" ;;
  both)
    install_one "v2" "$v2_ver" "" "$v2_tag"
    # v1 berdampingan: JANGAN buat symlink — perintah 'opencode' milik v2,
    # v1 dipanggil dengan 'opencode1'.
    if [ "$FORCE_CONFLICTS" -eq 0 ]; then
      warn "Mode berdampingan: memasang v1 dengan --force-conflicts (metadata sebagian build v2 menyatakan konflik dengan opencode1)."
      FORCE_CONFLICTS=1
    fi
    install_one "v1" "$v1_ver" "" "$v1_tag"
    ;;
esac

echo
info "Verifikasi hasil pemasangan:"
if [ "$TARGET" = "v2" ] || [ "$TARGET" = "both" ]; then
  printf "  opencode  -> "; opencode --version 2>/dev/null || echo "(gagal dijalankan)"
fi
if [ "$TARGET" = "v1" ] || [ "$TARGET" = "both" ]; then
  printf "  opencode1 -> "; opencode1 --version 2>/dev/null || echo "(gagal dijalankan)"
fi
echo
ok "Selesai! Jalankan 'opencode' untuk membuka TUI."
info "Berikutnya: 'opencode --help' (bantuan perintah) | update: bash install.sh --update | copot: bash install.sh --uninstall all"
info "Konfigurasi tersimpan di ~/.config/opencode (v2) dan ~/.config/opencode1 (v1) — tidak hilang saat update/uninstall paket."
}

# --- Menu interaktif -------------------------------------------------------------------
# Input dibaca dari /dev/tty (bukan stdin), jadi menu tetap jalan pada
# one-liner `curl ... | bash` — stdin di sana adalah pipa script-nya sendiri.
tty_available() { ( exec 9<>/dev/tty ) 2>/dev/null; }

menu_pause() {
  printf "\nTekan Enter untuk kembali ke menu..."
  IFS= read -r _ < /dev/tty || exit 0
}

run_menu() {
  local choice sub rc v2cur v1cur
  while true; do
    v2cur="$(installed_version v2)"; [ -n "$v2cur" ] || v2cur="belum terpasang"
    v1cur="$(installed_version v1)"; [ -n "$v1cur" ] || v1cur="belum terpasang"
    printf "\n${C_BOLD}=== Menu Utama ===${C_RESET}\n"
    printf "Status terpasang saat ini: v2 = %s | v1 = %s\n\n" "$v2cur" "$v1cur"
    printf "  1) Pasang OpenCode v2 (versi terbaru)\n"
    printf "  2) Pasang OpenCode v1 saja\n"
    printf "  3) Pasang v1 + v2 berdampingan\n"
    printf "  4) Cek update\n"
    printf "  5) Perbarui paket terpasang\n"
    printf "  6) Copot pemasangan...\n"
    printf "  7) Bantuan\n"
    printf "  0) Keluar\n\n"
    printf "Pilih (0-7): "
    IFS= read -r choice < /dev/tty || return 0
    rc=0
    case "$choice" in
      1) ( TARGET="v2"; do_install ) || rc=$? ;;
      2) ( TARGET="v1"; do_install ) || rc=$? ;;
      3) ( TARGET="both"; do_install ) || rc=$? ;;
      4) ( do_check_update ) || rc=$? ;;
      5) ( do_update ) || rc=$? ;;
      6)
        printf "\nCopot yang mana?\n  1) v1 saja\n  2) v2 saja\n  3) Semua (v1 + v2)\n  4) Hapus semua DATA saja (reset total — paket tetap terpasang)\n  0) Batal\n\nPilih (0-4): "
        IFS= read -r sub < /dev/tty || return 0
        case "$sub" in
          1) ( UNINSTALL="v1"; do_uninstall ) || rc=$? ;;
          2) ( UNINSTALL="v2"; do_uninstall ) || rc=$? ;;
          3) ( UNINSTALL="all"; do_uninstall ) || rc=$? ;;
          4) ( do_wipe_data ) || rc=$? ;;
          0) continue ;;
          *) warn "Pilihan tidak dikenal: $sub"; continue ;;
        esac ;;
      7) usage ;;
      0) ok "Selesai. Sampai jumpa!"; return 0 ;;
      *) warn "Pilihan tidak dikenal: $choice — masukkan angka 0-7."; continue ;;
    esac
    if [ "$rc" -ne 0 ]; then
      warn "Aksi terakhir berakhir dengan kode kesalahan $rc (lihat pesan error di atas)."
    fi
    menu_pause
  done
}

# --- Titik masuk: menu / pemasangan -------------------------------------------------------
if [ "$MODE" = "menu" ]; then
  tty_available || die "Menu interaktif membutuhkan terminal. Jalankan script langsung dari Termux, atau pakai opsi CLI (lihat --help)."
  if [ -n "$CUSTOM_VERSION" ] || [ "$TAG_OVERRIDE" -eq 1 ]; then
    warn "Mode menu: opsi --version/--tag diabaikan — pilihan versi diatur dari menu."
  fi
  run_menu
  exit 0
fi

# Tanpa argumen apa pun di terminal -> menu interaktif.
# OPENCODE_NO_MENU=1 (atau argumen CLI apa pun) menonaktifkannya.
if [ "$ARGC_ORIG" -eq 0 ] && [ -z "${OPENCODE_NO_MENU:-}" ] && tty_available; then
  run_menu
  exit 0
fi

do_install
