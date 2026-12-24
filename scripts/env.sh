#!/usr/bin/env bash
# Source environment for amba-fabric EDA tools and Python
export PROJ_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# OSS CAD Suite (Yosys, SBY, Icarus, Verilator, GTKWave, Boolector, Yices, Z3)
if [ -d "$HOME/oss-cad-suite" ]; then
    source "$HOME/oss-cad-suite/environment"
fi

# OpenSTA
: "${STA_BIN:=$(command -v sta || true)}"
export STA_BIN
if [ -f "$STA_BIN" ]; then
    _sta_dir="$(dirname "$STA_BIN")"
    case ":$PATH:" in
        *":$_sta_dir:"*) ;;
        *) export PATH="$_sta_dir:$PATH" ;;
    esac
    unset _sta_dir
fi

# SKY130 Liberty
export SKY130_LIB="${SKY130_LIB:-$HOME/.volare/volare/sky130/versions/0fe599b2afb6708d281543108caf8310912f54af/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib}"

# Build directory inside workspace (never use small /tmp tmpfs)
export BUILD_DIR="${BUILD_DIR:-$PROJ_DIR/build}"
mkdir -p "$BUILD_DIR/tmp" "$BUILD_DIR/results" "$BUILD_DIR/sim_build" "$PROJ_DIR/build"
export TMPDIR="$BUILD_DIR/tmp"
if [ -f "$SKY130_LIB" ]; then
    ln -sf "$SKY130_LIB" "$PROJ_DIR/build/sky130_tt.lib"
fi

# Python path
export PYTHONPATH="$PROJ_DIR:$PROJ_DIR/tb:$PROJ_DIR/tb/unit:$PROJ_DIR/tb/pyuvm:$PROJ_DIR/tb/models${PYTHONPATH:+:$PYTHONPATH}"
