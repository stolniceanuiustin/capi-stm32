#!/usr/bin/env bash
# Copyright (c) 2026 Analog Devices, Inc.
# SPDX-License-Identifier: BSD-3-Clause
#
# Find what the CAPI STM32 + AD4111 skill needs on THIS computer and say what is missing.
# Usage: check-setup.sh [board]     board: nucleo-f756zg | nucleo-f767zi | nucleo-h563zi | nucleo-h753zi
# Prints "OK <what>: <where>" or "MISSING <what>: <how to fix>". Exit 1 if anything is missing.
# On success it prints the export lines to use (EXPORT ...) and the OpenOCD to pass.
set -uo pipefail

board="${1:-}"
missing=0
ok()   { echo "OK      $1: $2"; }
miss() { echo "MISSING $1: $2"; missing=1; }

# ---- CAPI workspace: the folder that holds capi, capi-stm32, no-OS-click, libiio side by side
ws=""
for c in "${CAPI_WORKSPACE:-}" "${CAPI_DIR:+$(dirname "$CAPI_DIR")}" "$PWD" "$(dirname "$PWD")" \
         "$HOME" "$HOME/CAPI" "$HOME/capi-ws" "$HOME/workspace"; do
    [ -n "$c" ] && [ -d "$c/capi-stm32/boards" ] && ws="$c" && break
done
if [ -z "$ws" ]; then
    f=$(find "$HOME" -maxdepth 4 -type d -name capi-stm32 2>/dev/null | head -1)
    [ -n "$f" ] && [ -d "$f/boards" ] && ws="$(dirname "$f")"
fi
if [ -z "$ws" ]; then
    miss "capi-stm32" "not found. Clone https://github.com/analogdevicesinc/capi-stm32 next to capi, then set CAPI_WORKSPACE"
else
    ok "workspace" "$ws"
    ok "capi-stm32" "$ws/capi-stm32 ($(git -C "$ws/capi-stm32" log --oneline -1 2>/dev/null))"
fi

capi="${CAPI_DIR:-${ws:+$ws/capi}}"
if [ -n "$capi" ] && [ -f "$capi/sdk/cmake/capi_create_application.cmake" ]; then
    ok "capi" "$capi"
else
    miss "capi" "not found. Clone https://github.com/analogdevicesinc/capi into the workspace (or set CAPI_DIR)"
fi

click="${ws:+$ws/no-OS-click}"
if [ -n "$click" ] && [ -d "$click/drivers/adc/ad717x/iio" ] && [ -d "$click/util/include" ]; then
    ok "no-OS-click" "$click (branch $(git -C "$click" branch --show-current 2>/dev/null), $(git -C "$click" log --oneline -1 2>/dev/null))"
else
    miss "no-OS-click" "needs the AD717x IIO driver (drivers/adc/ad717x/iio). Clone https://github.com/analogdevicesinc/no-OS-click and check out the branch feature/iio"
fi

libiio="${LIBIIO_DIR:-${ws:+$ws/libiio}}"
if [ -n "$libiio" ] && [ -f "$libiio/capi/CMakeLists.txt" ]; then
    ok "libiio CAPI port" "$libiio"
else
    miss "libiio CAPI port" "not found. Clone https://github.com/CioRadu1/libiio into the workspace and check out capi-port-without-capi-value (or set LIBIIO_DIR)"
fi

# ---- tools
for t in cmake ninja python3 git; do
    command -v "$t" >/dev/null && ok "$t" "$(command -v "$t")" || miss "$t" "install it (CMake needs 3.27 or newer)"
done
if command -v cmake >/dev/null; then
    v=$(cmake --version | head -1 | awk '{print $3}')
    [ "$(printf '3.27\n%s\n' "$v" | sort -V | head -1)" = "3.27" ] || miss "cmake version" "$v is older than 3.27"
fi

# ---- compiler: any arm-none-eabi-gcc whose newlib has PRIu64 (Debian's does not)
gcc_ok=""
for g in "$(command -v arm-none-eabi-gcc 2>/dev/null)" /opt/arm-gnu-toolchain*/bin/arm-none-eabi-gcc \
         "$HOME"/arm-gnu-toolchain*/bin/arm-none-eabi-gcc; do
    [ -x "$g" ] || continue
    if printf '#include <inttypes.h>\nconst char *s = PRIu64;\n' | "$g" -x c -c -o /dev/null - 2>/dev/null; then
        gcc_ok="$g"; break
    fi
done
if [ -n "$gcc_ok" ]; then
    ok "arm-none-eabi-gcc" "$gcc_ok"
    echo "EXPORT PATH=$(dirname "$gcc_ok"):\$PATH"
else
    miss "arm-none-eabi-gcc" "none found that has PRIu64 (the Debian/Ubuntu package does not). Install the Arm GNU Toolchain from developer.arm.com and put its bin first on PATH"
fi

# ---- STM32CubeMX (generates the board's HAL project)
mx="${STM32CUBEMX:-}"
[ -z "$mx" ] && mx=$(command -v STM32CubeMX 2>/dev/null)
[ -z "$mx" ] && for p in /opt/st/STM32CubeMX/STM32CubeMX "$HOME"/STM32CubeMX/STM32CubeMX /usr/local/STMicroelectronics/STM32Cube/STM32CubeMX/STM32CubeMX; do
    [ -e "$p" ] && mx="$p" && break
done
[ -n "$mx" ] && ok "STM32CubeMX" "$mx" || miss "STM32CubeMX" "not found. Install it from st.com (or set STM32CUBEMX to its launcher); capi-stm32 pins the version in each board's .ioc"

# ---- the STM32Cube firmware package of the board's family
fam=""
case "$board" in
    nucleo-f756zg|nucleo-f767zi) fam=F7 ;;
    nucleo-h563zi) fam=H5 ;;
    nucleo-h753zi) fam=H7 ;;
    "") ;;
    *) miss "board" "'$board' is not one of nucleo-f756zg nucleo-f767zi nucleo-h563zi nucleo-h753zi" ;;
esac
if [ -n "$fam" ]; then
    want=$(grep -h -o "STM32Cube FW_${fam} V[0-9.]*" "$ws/capi-stm32/boards/$board/$board.ioc" 2>/dev/null | head -1)
    pkg=$(ls -d "$HOME/STM32Cube/Repository/STM32Cube_FW_${fam}_"* 2>/dev/null | head -1)
    if [ -n "$pkg" ]; then ok "STM32Cube FW_$fam" "$pkg (the .ioc asks for ${want:-?})"
    else miss "STM32Cube FW_$fam" "not in ~/STM32Cube/Repository. Install ${want:-STM32Cube FW_$fam} with STM32CubeMX (Help > Manage embedded software packages)"; fi
fi

# ---- OpenOCD: H5 needs ST's fork; the others take any OpenOCD that has the target script
ocd=""
cands="$(command -v openocd 2>/dev/null) /opt/st-openocd/bin/openocd $HOME/.local/st-openocd/bin/openocd"
case "$board" in nucleo-h563zi) tgt=target/stm32h5x.cfg ;; nucleo-h753zi) tgt=target/stm32h7x.cfg ;; *) tgt=target/stm32f7x.cfg ;; esac
for o in ${STM32_OPENOCD:-} $cands; do
    [ -x "$o" ] || continue
    out=$("$o" -c "adapter driver dummy" -f "$tgt" -c shutdown 2>&1 || true)
    case "$out" in *"Can't find"*) ;; *) ocd="$o"; break ;; esac
done
if [ -n "$ocd" ]; then
    ok "OpenOCD (${tgt##*/})" "$ocd"
    echo "EXPORT OPENOCD_PATH=$ocd   (pass as -DOPENOCD_PATH=$ocd)"
else
    miss "OpenOCD" "none has $tgt. For STM32H5 install ST's fork (github.com/STMicroelectronics/OpenOCD); for others any OpenOCD 0.12 with the ST-LINK driver"
fi

# ---- libiio 1.x client with the serial backend
if command -v iio_info >/dev/null; then
    info=$(iio_info --version 2>&1 | head -2)
    if echo "$info" | grep -q "version: 1\." && echo "$info" | grep -q serial; then ok "iio_info" "$(command -v iio_info) ($(echo "$info" | head -1))"
    else miss "libiio client" "$(command -v iio_info) is not libiio 1.x with the serial backend ($(echo "$info" | head -1)). Build libiio v1.0 with -DWITH_SERIAL_BACKEND=ON"; fi
else
    miss "libiio client" "iio_info not found. Build libiio v1.0 (github.com/analogdevicesinc/libiio) with -DWITH_SERIAL_BACKEND=ON"
fi

# ---- the board's ST-LINK virtual COM port (not a failure if absent: ask the user to plug it in)
port=$(ls /dev/serial/by-id/*STLink*-if02 2>/dev/null | head -1)
if [ -n "$port" ]; then ok "ST-LINK serial port" "$(readlink -f "$port")"; echo "EXPORT IIO_PORT=$(readlink -f "$port")"
else echo "NOTE    no ST-LINK serial port found: plug the Nucleo's ST-LINK USB cable in (not needed to build)"; fi

echo "EXPORT CAPI_WORKSPACE=${ws:-?}"
echo "EXPORT CAPI_DIR=${capi:-?}"
exit "$missing"
