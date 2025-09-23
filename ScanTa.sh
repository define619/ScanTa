#!/usr/bin/env bash
# ScanTa - Interactive Nmap helper
# Features: colored output, port-range picker, NSE selection, presets, history, error handling,
#           interactive --min-rate / --max-retries, reports, basic stats parsing
# Author: Tawsin Hossain - ScanTa edition
# Email: tawsinhossain156@gmail.com
# License: MIT

set -euo pipefail

# ===== Colors =====
RED="\033[0;31m"
GREEN="\033[0;32m"
YELLOW="\033[1;33m"
RESET="\033[0m"

cecho() { local color="$1"; shift; echo -e "${color}$*${RESET}"; }

# ===== Config =====
NMAP_SCRIPT_DIR="/usr/share/nmap/scripts"
HISTORY_FILE="${HOME}/.nmap_auto_history"
REPORT_DIR="${PWD}/reports"

# ===== Helpers =====
read_def() { local prompt="$1" default="$2" var; read -r -p "$prompt" var; [[ -z "$var" ]] && echo "$default" || echo "$var"; }

save_history() {
  local entry="$1"
  mkdir -p "$(dirname "$HISTORY_FILE")"
  printf "[%s] %s\n" "$(date '+%Y-%m-%d %H:%M:%S')" "$entry" >> "$HISTORY_FILE"
}

select_from_history() {
  if [[ ! -f "$HISTORY_FILE" ]]; then
    cecho "$YELLOW" "⚠ No history found."
    return 1
  fi
  echo "---- Last commands ----"
  nl -w2 -s'. ' -ba "$HISTORY_FILE" | tail -n 50
  echo "-----------------------"
  read -r -p "Enter history number to select (Enter to skip): " HNUM
  if [[ -n "$HNUM" && "$HNUM" =~ ^[0-9]+$ ]]; then
    ENTRY=$(sed -n "${HNUM}p" "$HISTORY_FILE" || true)
    if [[ -n "$ENTRY" ]]; then
      # strip timestamp
      echo "$ENTRY" | sed -E 's/^\[[^]]+\] //'
      return 0
    fi
  fi
  return 1
}

spinner_wait() {
  local pid=$1
  local spinner='-\|/'
  local i=0
  while kill -0 "$pid" 2>/dev/null; do
    i=$(( (i+1) %4 ))
    printf "\rRunning... %s" "${spinner:$i:1}"
    sleep 0.18
  done
  wait "$pid" 2>/dev/null || true
  printf "\r"
  cecho "$GREEN" "✔ Done."
}

parse_stats() {
  local gn="$1"
  if [[ ! -f "$gn" ]]; then
    cecho "$YELLOW" "⚠ No greppable output to parse."
    return
  fi
  local OPEN_PORTS SERVICES HOSTS_UP
  OPEN_PORTS=$(grep -E "/open/" "$gn" | wc -l || echo 0)
  SERVICES=$(grep -E "/open/" "$gn" | awk -F'Ports: ' '{print $2}' | awk -F' ' '{print $3}' | sort -u | tr '\n' ',' | sed 's/,$//' || true)
  HOSTS_UP=$(grep -E "^Host: " "$gn" | wc -l || echo 0)
  echo "---- Scan statistics ----"
  cecho "$GREEN" "Hosts scanned (lines): $HOSTS_UP"
  cecho "$GREEN" "Open port entries found: $OPEN_PORTS"
  if [[ -n "$SERVICES" ]]; then
    cecho "$GREEN" "Services seen: $SERVICES"
  else
    cecho "$YELLOW" "Services seen: (none)"
  fi
  echo "-------------------------"
}

valid_port_expr() {
  local p="$1"
  if [[ "$p" =~ ^([0-9]+(-[0-9]+)?)(,([0-9]+(-[0-9]+)?))*$ ]]; then
    return 0
  fi
  return 1
}

prompt_for_target() {
  local prompt_msg="$1" ans=""
  while :; do
    read -r -p "$prompt_msg" ans
    ans=$(echo "$ans" | tr -d '\r')
    if [[ -n "$ans" ]]; then
      echo "$ans"
      return 0
    fi
    cecho "$YELLOW" "⚠ No target entered."
    read -r -p "Try again or press 'q' to cancel: " choice
    if [[ "$choice" == 'q' || "$choice" == 'Q' ]]; then
      cecho "$RED" "✘ Operation cancelled by user."
      return 1
    fi
  done
}

# ===== Ensure nmap present =====
if ! command -v nmap >/dev/null 2>&1; then
  cecho "$RED" "✘ Error: Nmap is not installed. Please install Nmap first."
  exit 1
else
  cecho "$GREEN" "✔ Nmap found, scans can be run!"
fi

# ===== MAIN =====
echo
cecho "$GREEN" "======== ScanTa - Interactive Nmap helper ========"

# Option to pick previous command
read -r -p "Do you want to pick a previous command from history? (y/N): " pick_hist
HIST_CMD=""
if [[ "$pick_hist" =~ ^[Yy]$ ]]; then
  if HIST_CMD=$(select_from_history || true); then
    if [[ -n "$HIST_CMD" ]]; then
      cecho "$YELLOW" "Selected from history:"
      echo "$HIST_CMD"
      read -r -p "Use this exactly as-is? (y/N): " useit
      if [[ "$useit" =~ ^[Yy]$ ]]; then
        cecho "$GREEN" "✔ Running historical command..."
        eval "$HIST_CMD"
        exit 0
      fi
    fi
  fi
fi

# Target selection
echo
echo "Target selection:"
echo " 1) Single target (IP or domain)"
echo " 2) Multiple targets from file (one per line, e.g., targets.txt)"
read -r -p "Your choice (1/2): " TCHOICE
TARGETS=()
if [[ "$TCHOICE" == "2" ]]; then
  while :; do
    read -r -p "Targets filename (default: targets.txt): " TF
    TF=${TF:-targets.txt}
    if [[ -f "$TF" ]]; then
      while IFS= read -r t; do [[ -z "$t" ]] && continue; TARGETS+=("$t"); done < "$TF"
      [[ ${#TARGETS[@]} -gt 0 ]] && break
      cecho "$YELLOW" "⚠ File is empty: $TF"
    else
      cecho "$YELLOW" "⚠ File not found: $TF"
    fi
    read -r -p "Do you want to (1) re-enter filename (2) enter targets manually (3) cancel? " opt
    case "$opt" in
      1) continue ;;
      2)
        cecho "$YELLOW" "Enter targets one per line. End with empty line."
        while :; do
          read -r t
          [[ -z "$t" ]] && break
          TARGETS+=("$t")
        done
        break
        ;;
      *) cecho "$RED" "✘ Cancelled."; exit 1 ;;
    esac
  done
else
  SINGLE=""
  if ! SINGLE=$(prompt_for_target "Target (IP or domain): "); then
    exit 1
  fi
  TARGETS+=("$SINGLE")
fi

# Scan options
echo
echo "Select scan options (comma separated if multiple):"
echo " 1) -sS (TCP SYN scan)"
echo " 2) -sV (Service/version detection)"
echo " 3) -O (OS detection)"
echo " 4) -sU (UDP scan - slow!)"
echo " 5) -A (Aggressive: -sV -sC -O --traceroute)"
echo " 6) -Pn (No ping)"
echo " 7) -sC (Default scripts)"
echo " 8) Custom flags"
read -r -p "Example: 1,2 or 5 : " OPTS_IN
FLAGS=()
IFS=',' read -ra CHOICES <<< "${OPTS_IN:-}"
for c in "${CHOICES[@]}"; do
  case "$c" in
    1) FLAGS+=("-sS") ;;
    2) FLAGS+=("-sV") ;;
    3) FLAGS+=("-O") ;;
    4) FLAGS+=("-sU") ;;
    5) FLAGS+=("-A") ;;
    6) FLAGS+=("-Pn") ;;
    7) FLAGS+=("-sC") ;;
    8) read -r -p "Enter custom flags: " CUSTOM; # split into words
       for part in $CUSTOM; do FLAGS+=("$part"); done
       ;;
    "" ) : ;;
    *) cecho "$YELLOW" "⚠ Unknown option: $c, ignored." ;;
  esac
done

# NSE scripts selection (simple)
read -r -p "Use NSE scripts? (y/N): " USE_SCRIPTS
if [[ "$USE_SCRIPTS" =~ ^[Yy]$ ]] && [[ -d "$NMAP_SCRIPT_DIR" ]]; then
  mapfile -t SCRIPTS < <(ls "$NMAP_SCRIPT_DIR"/*.nse 2>/dev/null | xargs -n1 basename | sed 's/\.nse$//' | sort)
  PAGE_SIZE=50
  total=${#SCRIPTS[@]}
  page=0
  while :; do
    start=$(( page * PAGE_SIZE ))
    end=$(( start + PAGE_SIZE - 1 ))
    (( end >= total )) && end=$(( total - 1 ))
    echo "Showing scripts $((start+1)) .. $((end+1)) of $total"
    for i in $(seq $start $end); do
      idx=$(( i + 1 ))
      printf " %4d) %s\n" "$idx" "${SCRIPTS[$i]}"
    done
    echo "Commands: [n]ext, [p]rev, [q]uit, or enter selection (e.g., 1,3-5 or http-* or d for default)"
    read -r -p "Select scripts: " SCHOICE_NSE
    SCHOICE_NSE=$(echo "$SCHOICE_NSE" | tr -d '[:space:]')
    [[ -z "$SCHOICE_NSE" || "$SCHOICE_NSE" =~ ^[Qq]$ ]] && break
    [[ "$SCHOICE_NSE" =~ ^[Dd]$ ]] && { FLAGS+=("-sC"); break; }
    if [[ "$SCHOICE_NSE" =~ ^c:(.+) ]]; then
      FLAGS+=("--script=${BASH_REMATCH[1]}")
      break
    fi
    FLAGS+=("--script=${SCHOICE_NSE}")
    cecho "$GREEN" "Selected scripts: ${SCHOICE_NSE}"
    break
  done
fi

# Version intensity prompt if -sV present
if printf '%s\n' "${FLAGS[@]}" | grep -q -- '--?sV\|-sV' || printf '%s\n' "${FLAGS[@]}" | grep -q -e '-A'; then
  if ! printf '%s\n' "${FLAGS[@]}" | grep -q -- '--version-intensity'; then
    read -r -p "Set version-intensity (0-9, Enter for default 7): " VINT
    if [[ "$VINT" =~ ^[0-9]$ ]]; then
      FLAGS+=("--version-intensity" "$VINT")
    else
      cecho "$YELLOW" "Using default version-intensity 7."
    fi
  fi
fi

# Ports
echo
read -r -p "Ports: (1) top-1000 (2) custom list (3) range (4) all (-p-): " PORT_CHOICE
case "$PORT_CHOICE" in
  2)
    while :; do
      read -r -p "Enter custom ports: " PORTS
      if valid_port_expr "$PORTS"; then
        FLAGS+=("-p" "$PORTS")
        break
      else
        cecho "$YELLOW" "Invalid port expression."
      fi
    done
    ;;
  3)
    while :; do
      read -r -p "Range start: " RS
      read -r -p "Range end: " RE
      if [[ "$RS" =~ ^[0-9]+$ && "$RE" =~ ^[0-9]+$ && "$RS" -le "$RE" ]]; then
        FLAGS+=("-p" "${RS}-${RE}")
        break
      else
        cecho "$YELLOW" "Invalid range."
      fi
    done
    ;;
  4) FLAGS+=("-p" "-") ;;
  *) : ;;
esac

# Prompt user for speed tuning options (min-rate / max-retries)
echo
read -r -p "Set --min-rate in packets/sec (press Enter for default 500): " MIN_RATE
MIN_RATE=${MIN_RATE:-500}
if ! [[ "$MIN_RATE" =~ ^[0-9]+$ ]]; then
  cecho "$YELLOW" "⚠ Invalid --min-rate ('$MIN_RATE'), using default 500."
  MIN_RATE=500
fi

read -r -p "Set --max-retries (press Enter for default 2): " MAX_RETRIES
MAX_RETRIES=${MAX_RETRIES:-2}
if ! [[ "$MAX_RETRIES" =~ ^[0-9]+$ ]]; then
  cecho "$YELLOW" "⚠ Invalid --max-retries ('$MAX_RETRIES'), using default 2."
  MAX_RETRIES=2
fi

read -r -p "Add speed tuning flags (--min-rate/--max-retries)? (Y/n): " USE_SPEED
if [[ -z "$USE_SPEED" || "$USE_SPEED" =~ ^[Yy]$ ]]; then
  FLAGS+=("--min-rate" "${MIN_RATE}" "--max-retries" "${MAX_RETRIES}")
  cecho "$GREEN" "Using --min-rate ${MIN_RATE} and --max-retries ${MAX_RETRIES}"
else
  cecho "$YELLOW" "Speed tuning flags will NOT be added."
fi

# Save report
echo
read -r -p "Save report? (y/N): " SAVE
OUT_FLAGS=()
OUT_BASE=""
if [[ "$SAVE" =~ ^[Yy]$ ]]; then
  read -r -p "Base filename (default auto): " OUT_BASE
  OUT_BASE=${OUT_BASE:-nmap_report_$(date +%Y%m%d_%H%M%S)}
  echo "Format: 1) Normal (-oN) 2) Grepable (-oG) 3) XML (-oX) 4) All (-oA)"
  read -r -p "Choice (1/2/3/4): " FCHOICE
  case "$FCHOICE" in
    1) OUT_FLAGS+=("-oN" "${OUT_BASE}.nmap") ;;
    2) OUT_FLAGS+=("-oG" "${OUT_BASE}.gnmap") ;;
    3) OUT_FLAGS+=("-oX" "${OUT_BASE}.xml") ;;
    4) OUT_FLAGS+=("-oA" "${OUT_BASE}") ;;
    *) OUT_FLAGS+=("-oN" "${OUT_BASE}.nmap") ;;
  esac
fi

# Schedule or run now
echo
read -r -p "Do you want to (1) Run now or (2) Schedule the scan? " SCHEDULE_CHOICE
mkdir -p "$REPORT_DIR"

run_scan_single() {
  local target="$1"
  local outbase="${OUT_BASE:-nmap_${target}_$(date +%Y%m%d_%H%M%S)}"
  local outdir="${REPORT_DIR}/${outbase}"
  mkdir -p "$outdir"
  local tmp_gn
  tmp_gn="$(mktemp "${TMPDIR:-/tmp}/nmap_gnmap.XXXXXX")"

  # Build command array. We'll always write a greppable tmp file for parsing
  local CMD=(nmap)
  for f in "${FLAGS[@]}"; do CMD+=("$f"); done

  # append user chosen output flags (if any)
  for f in "${OUT_FLAGS[@]}"; do CMD+=("$f"); done

  # ensure greppable temporary output exists for stats parsing
  CMD+=("-oG" "${tmp_gn}")
  CMD+=("$target")

  # Create printable command string for history and display
  local CMD_STR
  printf -v CMD_STR '%q ' "${CMD[@]}"

  cecho "$YELLOW" "Running: $CMD_STR"
  save_history "$CMD_STR"

  # Run command in background and spinner
  "${CMD[@]}" & pid=$!
  spinner_wait "$pid"

  # move greppable file into report dir (if exists)
  mv -f "${tmp_gn}" "${outdir}/scan.gnmap" 2>/dev/null || true

  # If OUT_FLAGS included outputs that created files in cwd, try to move them into outdir
  if [[ -n "$OUT_BASE" ]]; then
    shopt -s nullglob
    for f in "${OUT_BASE}"*; do
      mv -f "$f" "${outdir}/" 2>/dev/null || true
    done
    shopt -u nullglob
  fi

  cecho "$GREEN" "✔ Report directory: $outdir"
  parse_stats "${outdir}/scan.gnmap"
}

if [[ "$SCHEDULE_CHOICE" == "1" ]]; then
  for t in "${TARGETS[@]}"; do
    run_scan_single "$t"
  done
else
  cecho "$YELLOW" "⚠ Scheduling skipped. You can add at/cron scheduling if needed."
fi

cecho "$GREEN" "✔ All done."
exit 0
