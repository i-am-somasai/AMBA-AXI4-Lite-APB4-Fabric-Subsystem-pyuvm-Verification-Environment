# AMBA AXI4-Lite / APB4 Fabric

A synthesizable Verilog-2005 AMBA AXI4-Lite 2x4 crossbar and APB4 peripheral subsystem (`amba_fabric_top`) with dual clock domains and an open-source verification environment. It includes cocotb unit and block tests, a `pyuvm` constrained-random scoreboard, passive functional coverage, Verilator code coverage, SymbiYosys formal checks, Yosys mutation testing, and SKY130 synthesis/STA scripts.

<!-- BEGIN:metrics:readme_badges -->
[![AMBA Fabric CI](https://github.com/i-am-somasai/AMBA-AXI4-Lite-APB4-Fabric-Subsystem-pyuvm-Verification-Environment/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/i-am-somasai/AMBA-AXI4-Lite-APB4-Fabric-Subsystem-pyuvm-Verification-Environment/actions/workflows/ci.yml)
[![CI Status](https://img.shields.io/badge/CI-PASS-brightgreen.svg)](https://github.com/i-am-somasai/AMBA-AXI4-Lite-APB4-Fabric-Subsystem-pyuvm-Verification-Environment/actions/runs/46172975239)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
<!-- END:metrics:readme_badges -->

<!-- BEGIN:metrics:readme_headline -->
- **Tests & Regression:** 96/96 XML runs PASS (40/40 Spec IDs); 200,000 Verilator + 200,000 Icarus random txns (0 mismatches).
- **Coverage & Formal:** 100.00% functional (267/267 reachable bins; 36 waived illegal/contradictory bins); Verilator line 92.4%, branch 91.6%, expr 93.8%, toggle 76.2%, FSM state 100.0%; 10/10 formal suites PASS (84 covers).
- **Mutation & Bugs:** 219/240 mutants killed (91.25% raw, 98.21% conservative adj. 219/223); 17/17 sanity killed; 24 bugs fixed (15 RTL, 9 TB/formal/tooling).
- **SKY130 Synth/STA:** 9,237 cells, 138,086.19 µm²; pre-layout `clk_sys` 34.97 MHz (WNS -18.60 ns vs 100 MHz target; datapath+I/O ref 62.89 MHz); `clk_slow` MET (+16.64 ns), hold MET (+0.23 ns).
<!-- END:metrics:readme_headline -->

![Crossbar contention waveform](docs/img/contention.png)

## Architecture

The top-level module [`rtl/amba_fabric_top.v`](rtl/amba_fabric_top.v) connects two AXI4-Lite masters to four slave regions through `axil_xbar`, with an internal default slave (`axil_default_slave`) returning `DECERR` on unmapped addresses. Two external clocks (`clk_sys` and `clk_slow`) pass through separate 2-FF reset synchronizers (`rst_sync`), and `axil_cdc_bridge` bridges `S3` transactions into the `clk_slow` register block using Gray-pointer asynchronous FIFOs (`async_fifo`).

```mermaid
flowchart TD
    M0["AXI Master 0"] ==> XBAR
    M1["AXI Master 1"] ==> XBAR
    subgraph SYS["clk_sys Domain (amba_fabric_top)"]
        XBAR["2x4 Crossbar (axil_xbar) + axil_decoder + axil_default_slave"]
        XBAR -->|S0| BRG["axil2apb_bridge"]
        XBAR -->|S1| RAM["axil_ram (1 KB)"]
        XBAR -->|S2| CSR["axil_csr + IRQ agg"]
        XBAR -->|S3| CDC["axil_cdc_bridge"]
        BRG --> ADEC["apb_decoder"]
        ADEC --> UART["apb_uart"]
        ADEC --> TMR["apb_timer"]
        ADEC --> GPIO["apb_gpio"]
    end
    subgraph SLOW["clk_slow Domain"]
        SREGS["slow_regs (ID, SCRATCH, COUNTER, CTRL)"]
    end
    CDC <==> SREGS
    UART -->|irq| CSR
    TMR -->|irq| CSR
    GPIO -->|irq| CSR
    CSR -->|irq_o| IRQ["irq_o"]
```

### Memory Map

<!-- BEGIN:metrics:readme_memory_map -->
| Slave Port | Peripheral / Block | Address Base | Decoded Slot Range (Size) | Clock Domain | Description |
|---|---|---|---|---|---|
| **S0** | **APB4 Subsystem** | `0x4000_0000` | `0x4000_0000 - 0x4000_FFFF` (64 KB) | `clk_sys` | APB bridge and peripheral multiplexer (`rtl/axil/axil_decoder.v`) |
| | *APB UART* | `0x4000_0000` | `0x4000_0000 - 0x4000_0010` (`4 KB` sub-slot `0x4000_0000 - 0x4000_0FFF`) | `clk_sys` | TX/RX data, status, baud divisor, loopback |
| | *APB Timer* | `0x4000_1000` | `0x4000_1000 - 0x4000_100C` (`4 KB` sub-slot `0x4000_1000 - 0x4000_1FFF`) | `clk_sys` | 32-bit counter, load value, control/status |
| | *APB GPIO* | `0x4000_2000` | `0x4000_2000 - 0x4000_2010` (`4 KB` sub-slot `0x4000_2000 - 0x4000_2FFF`) | `clk_sys` | Direction, output, input, interrupt enable |
| **S1** | **Scratchpad RAM** | `0x5000_0000` | `0x5000_0000 - 0x5000_0FFF` (4 KB slot; `0x5000_0000 - 0x5000_03FF` = `1 KB` RAM) | `clk_sys` | Byte-addressable scratchpad; offset `>= 0x400` returns `SLVERR` |
| **S2** | **System CSR** | `0x6000_0000` | `0x6000_0000 - 0x6000_00FF` (256 B slot; `0x6000_0000 - 0x6000_0020` active regs) | `clk_sys` | Identification, scratchpads, IRQ aggregation |
| **S3** | **CDC Slow Regs** | `0x7000_0000` | `0x7000_0000 - 0x7000_00FF` (256 B slot; `0x7000_0000 - 0x7000_000C` active regs) | `clk_slow` | Asynchronous CDC bridge to slow registers |
| **Default** | **Error Slave** | *All Other* | Unmapped address space | `clk_sys` | Returns `DECERR` on unmapped access |
<!-- END:metrics:readme_memory_map -->

Module ports, parameters, and register definitions are in [`docs/interfaces.md`](docs/interfaces.md).

## Verification

- **L0 Unit (`tb/unit/`):** Standalone `cocotb` tests for `rst_sync`, `sync_fifo`, `async_fifo`, `rr_arbiter`, `axil_decoder`, `axil_default_slave`, `axil_ram`, `axil_csr`, and a `hello_world` smoke test.
- **L1 Block (`tb/block/`):** Standalone `cocotb` tests for `axil_xbar`, `axil2apb_bridge`, `apb_uart`, `apb_timer`, `apb_gpio`, `axil_cdc_bridge`, and top-level integration (`test_amba_fabric_top.py`).
- **L2 Subsystem (`tb/pyuvm/`):** `FabricEnv` uses two `pyuvm.uvm_agent` master agents (`AxilMasterAgent` with sequencer, driver, and monitor), directed and constrained-random sequences, and `FabricScoreboard` checking against Python reference models in [`tb/models/`](tb/models). Slave responders (`AxilSlaveResponder`, `ApbSlaveResponder`) and peripheral models are plain `cocotb` Python models rather than `uvm_agent` classes ([`docs/decisions.md`](docs/decisions.md) `DEC-005`).
- **Coverage:** Functional covergroups in [`tb/pyuvm/func_cov/fabric_cov.py`](tb/pyuvm/func_cov/fabric_cov.py) are sampled only by passive pin monitors in [`tb/pyuvm/monitors/fabric_monitors.py`](tb/pyuvm/monitors/fabric_monitors.py), checked by [`scripts/check_no_synthetic_cov.sh`](scripts/check_no_synthetic_cov.sh). Code coverage is collected with Verilator across the 20-seed regression.
- **Formal (`formal/`):** 10 SymbiYosys suites (`k-induction`, `abc pdr`, and bounded `BMC`) checking protocol stability, FIFO data integrity, arbiter fairness, timer countdown, and bridge invariants.
- **Mutation & Sanity (`mutation/`):** A frozen 240-mutant Yosys `mutate` suite (30 per module across 8 modules) with equivalence triage in [`mutation/check_equiv.py`](mutation/check_equiv.py), plus 17 injected-bug sanity checks in [`mutation/sanity/run_sanity.py`](mutation/sanity/run_sanity.py).
- **CDC:** Dual-clock `async_fifo` and `axil_cdc_bridge` checks across 3 `clk_slow` periods (`25.0`, `10.3`, `6.0 ns`) and 3 clock offsets each, plus independent domain reset recovery (`CD-03`).

## Results

All metrics below are generated from [`docs/metrics.json`](docs/metrics.json); expanded tables are in [`docs/results.md`](docs/results.md).

<!-- BEGIN:metrics:readme_metrics_table -->
| Metric | Measured Value | Spec Reference | Log Reference / Tool |
|---|---|---|---|
| **RTL Modules / Lines of RTL** | **17 modules / 3,200 lines** (non-blank, non-comment) | Section 17 | [`docs/metrics.json`](docs/metrics.json) |
| **Test Definitions / XML Runs / Spec Map** | **61 Python tests / 96 XML runs (96 PASS, 0 FAIL) / 40/40 Spec IDs** | Section 9 | [`docs/test_map.csv`](docs/test_map.csv), [`docs/vplan.md`](docs/vplan.md) |
| **Random Transactions Executed** | **200,000 transactions** (20 Verilator seeds `1..20` × 10,000 txns, 0 mismatches; plus 20 Icarus seeds `601..620` = 200,000 txns) | Section 9.1 (XB-13) | [`docs/logs/verilator_20seeds.log`](docs/logs/verilator_20seeds.log), [`docs/logs/regression_20seeds.log`](docs/logs/regression_20seeds.log) |
| **Functional Coverage (cocotb-coverage)** | **100.00% (267/267 reachable bins)** across 24 merged YAMLs; 36 waived illegal/contradictory bins | Section 10 | [`docs/logs/func_cov.log`](docs/logs/func_cov.log), [`docs/coverage_waivers.md`](docs/coverage_waivers.md) |
| **Code Coverage (Verilator)** | **Line 92.4% (496/537) \| Branch 91.6% (501/547) \| Expr 93.8% (1036/1105) \| Toggle 76.2% (10821/14202) \| FSM State 100.0% (5/5)** | Section 10 | [`docs/logs/code_cov_summary.txt`](docs/logs/code_cov_summary.txt) |
| **Formal Verification (SymbiYosys + Boolector / ABC)** | **10/10 suites PASS** (3 `k-induction (prove)`, 1 `PDR (prove)`, 1 `k-induction (prove) + BMC depth 20`, 5 `BMC depth 20..30`; 84 cover traces reached in 152s) | Section 11 | [`docs/logs/formal_suite.log`](docs/logs/formal_suite.log) |
| **CDC Clock Ratios & Phases Swept** | **3 slow periods (25.0 ns, 10.3 ns, 6.0 ns) × 3 phases**; formal `async_fifo` BMC depth 25 & `axil_cdc_bridge` BMC depth 30 | Section 9.1 (CD-01) | [`formal/async_fifo.sby`](formal/async_fifo.sby), [`docs/logs/func_cov.log`](docs/logs/func_cov.log) |
| **Mutation Testing (Yosys `mutate`)** | **Baseline 165/240 (68.75%) → Final 219/240 (91.25% raw)**, 0 timeouts, 0 build errors; **17 unbounded-proven/dead equivalent** (14 `equiv_induct`/SBY `prove` + 3 dead-signal), **0 bounded-equivalent (depth 10)**, **4 residual**; **Conservative Adj. 98.21% (219/223)**; Bounded-Incl. Adj. 98.21% (219/223) | Section 12 | [`docs/logs/mutation.log`](docs/logs/mutation.log), [`docs/mutation_report.md`](docs/mutation_report.md) |
| **Bugs Found & Resolved** | **24 bugs (BUG-001–BUG-024)**: 15 RTL + 9 TB/formal/tooling | Section 6 | [`docs/bugs.md`](docs/bugs.md) |
| **Crossbar Added Latency (Cycles)** | **0 cycles added latency** (verified via XB-06 parallel transfer check) | Section 7.2 | [`docs/img/contention.png`](docs/img/contention.png), [`tb/block/test_axil_xbar.py`](tb/block/test_axil_xbar.py) |
| **Synthesis (SKY130 HD, `RAM_DEPTH=64`)** | **9,237 cells / 3,630 flops** (2,048 RAM flops) / **138,086.19 µm²** (74.78% sequential) | Section 13 | [`synth/synth.ys`](synth/synth.ys), [`docs/logs/synth.log`](docs/logs/synth.log) |
| **STA (OpenSTA): Target 100 MHz (10.0 ns)** | **VIOLATED: WNS -18.60 ns / TNS -54046.39 ns** (full timed netlist; pre-layout unbuffered `rst_sys_n`, fanout 958, slew 29.27 ns); **`clk_slow` MET (+16.64 ns)**, **Hold MET (+0.23 ns)**; datapath+I/O ref WNS -5.89 ns | Section 13 | [`docs/logs/sta.log`](docs/logs/sta.log), [`synth/amba_fabric.sdc`](synth/amba_fabric.sdc) |
| **STA (OpenSTA): Achieved $F_{\max}$** | **34.97 MHz (28.60 ns)** full pre-layout netlist; **62.89 MHz (15.90 ns)** datapath+I/O reference (`rst_sync` Q isolated in STA only) | Section 13 | [`docs/logs/fmax_sweep.log`](docs/logs/fmax_sweep.log) |
| **Continuous Integration Status** | **PASS** ([run `46172975239`](https://github.com/i-am-somasai/AMBA-AXI4-Lite-APB4-Fabric-Subsystem-pyuvm-Verification-Environment/actions/runs/46172975239), commit `9cd95f7f0eae5a45a5fb4d13aa0c0378787e14d5`, `4m 6s`: Covers check_no_synthetic_cov, check_bug_refs, check_docs_consistency, Verilator lint, L0 unit, L1 block, 3-seed Icarus regress, 17 sanity mutants, 10/10 formal, 24-mutant sampled mutation smoke, and artifact upload; SKY130 synthesis/STA, full 20-seed coverage, and the full 240-mutant run are local only) | Section 14 | [`.github/workflows/ci.yml`](.github/workflows/ci.yml) |
| **Out-of-Scope Items (`S-02/S-03`, `X-01/X-02`)** | **N/A (out of scope)**: gate-level sim (`S-02`), OpenLane GDSII (`S-03`), RISC-V CPU (`X-01`), multi-outstanding AXI4 (`X-02`) | Section 1.4 / 13.5 | [`docs/spec.md`](docs/spec.md) |
<!-- END:metrics:readme_metrics_table -->

### Formal Verification

<!-- BEGIN:metrics:readme_formal_summary -->
All **10 SymbiYosys formal suites PASS** (`0` failures, **84 cover traces** reached across 152s total runtime, [`docs/logs/formal_suite.log`](docs/logs/formal_suite.log)):
- **Unbounded `k-induction (prove)` (`smtbmc boolector`):** `apb_timer` (`4` covers), `rr_arbiter` (`3` covers), `sync_fifo` (`8` covers).
- **Unbounded `PDR (prove)` (`abc pdr`):** `axil2apb_bridge` (`10` covers) (1-bit causality enforced directly in `formal/axil2apb_bridge_props.v`).
- **Hybrid (`prv+bmc`):** `axil_csr` (`k-induction (prove)` + `BMC depth 20`, `5` covers per `DEC-006`).
- **Bounded model checking (`BMC depth N`):** `apb_uart` (`BMC depth 25`, `9` covers), `async_fifo` (`BMC depth 25`, multiclock, `4` covers), `axil_cdc_bridge` (`BMC depth 30`, multiclock, `5` covers), `axil_ram` (`BMC depth 20`, `5` covers), `axil_xbar` (`BMC depth 20`, `31` covers) (bounded rationales documented in [`docs/limitations.md`](docs/limitations.md)).
- **Scope note (`DEC-007`):** `rr_arbiter` is a standalone formally verified and unit-tested library block and is not instantiated inside `axil_xbar` (which uses inline registered round-robin arbiters).
<!-- END:metrics:readme_formal_summary -->

### Mutation Testing

<!-- BEGIN:metrics:readme_mutation_summary -->
Evaluated on a frozen deterministic 240-mutant suite (`30` mutants per module across `8` RTL modules, seed `42`, [`mutation/mutant_list_240.json`](mutation/mutant_list_240.json)) using isolated process-group execution (`mutation/run_mutants.py`) and strict `$paramod*axil_xbar` module scoping ([`docs/mutation_report.md`](docs/mutation_report.md)):
- **Baseline (before gap tests):** `165/240` killed (**`68.75%` raw**), `64` survived, `11` timeouts, `0` build errors.
- **Final (same 240-mutant list):** **`219/240` killed (`91.25%` raw)**, **`0` timeouts**, **`0` build errors**.
- **Unbounded Equivalence & Adjusted Scores:** Of `21` survivors, **`17` are unbounded-proven equivalent or structurally dead** (`14` by Yosys `equiv_induct` / SymbiYosys `prove` `abc pdr` in [`docs/logs/mutation_equiv.log`](docs/logs/mutation_equiv.log) + `3` signal-level dead-wire proofs on `axil_default_slave._unused_inputs`), `0` remain `bounded-equivalent (depth 10)`, and **`4` are residual non-equivalent survivors**. **Conservative adjusted score (unbounded/dead only):** **`98.21%` (`219/223`)**; **Adjusted score including bounded-equivalent (depth 10):** **`98.21%` (`219/223`)**.
- **Sanity Check:** **`17/17` KILLED** (`0` survived, `0` invalid; [`docs/logs/sanity.log`](docs/logs/sanity.log)).
<!-- END:metrics:readme_mutation_summary -->

### Synthesis and Timing (SKY130 HD)

<!-- BEGIN:metrics:readme_synth_sta_summary -->
Synthesized for SKY130 HD (`tt_025C_1v80`, `RAM_DEPTH=64` = `2,048` RAM flops) using Yosys [`synth/synth.ys`](synth/synth.ys) and analyzed with OpenSTA [`synth/sta.tcl`](synth/sta.tcl) and [`synth/fmax_sweep.py`](synth/fmax_sweep.py):
- **Area & Cells:** **`9,237` cells**, **`3,630` flip-flops** (`1,140` `dfrtp_1` + `10` `dfstp_1` + `2,480` `edfxtp_1`), **`138,086.19 µm²`** (`74.78%` sequential; [`docs/logs/synth.log`](docs/logs/synth.log)).
- **CDC / Gray-Pointer STA Constraints (Spec Section 13.2):** [`synth/amba_fabric.sdc`](synth/amba_fabric.sdc) declares `clk_sys` (`10.0 ns` / `100 MHz`) and `clk_slow` (`24.0 ns` / `41.67 MHz`) in `set_clock_groups -asynchronous`, avoiding brittle cell-level `set_max_delay` paths across the Cummings Gray-pointer synchronizer chains (`sync_w2r_q1/q2`, `sync_r2w_q1/q2`), while relying on single-bit Gray-code transitions verified by formal multiclock BMC. External `rst_n` false-pathing targets **only** `rst_n -> rst_sync`; `rst_sys_n`/`rst_slow_n` recovery & removal paths stay timed (`DEC-011`).
- **100 MHz Target (`10.0 ns`) Result — `VIOLATED`:** Full pre-layout netlist **WNS = `-18.60 ns`**, **TNS = `-54046.39 ns`**, achieved $F_{\max}$ = **`34.97 MHz` (`28.60 ns`)** because pre-layout synthesis leaves `rst_sys_n` unbuffered (`fanout=958`, `cap=3.46 pF`, `slew=29.27 ns`). Secondary clock `clk_slow` (`41.67 MHz`) **MET** with **`+16.64 ns`** slack, and hold **MET** (`+0.23 ns`). Isolating `rst_sync` Q in STA as a pre-CTS core+I/O reference yields datapath+I/O **WNS = `-5.89 ns`** (**`62.89 MHz`** at `15.90 ns`; pure reg-to-reg slack `-4.15 ns`), with physical CTS/reset-tree closure (`S-03` OpenLane) out of scope.
<!-- END:metrics:readme_synth_sta_summary -->

Pre-layout STA misses the 100 MHz `clk_sys` target because `rst_sys_n` drives 958 unbuffered flip-flops prior to physical reset-tree buffering (`S-03` OpenLane is out of scope).

## Bugs Found and What They Taught

<!-- BEGIN:metrics:readme_bugs_summary -->
All **24 discovered bugs (`BUG-001`–`BUG-024`)** (15 RTL defects + 9 testbench/formal/tooling defects) are documented with root cause and verified regression references in [`docs/bugs.md`](docs/bugs.md) (enforced by [`scripts/check_bug_refs.py`](scripts/check_bug_refs.py)). Three representative fixes:
<!-- END:metrics:readme_bugs_summary -->

- **Crossbar write deadlock (`BUG-022`):** SymbiYosys BMC failed at step 3 when a master changed `AWADDR` after the `AW` handshake before sending `W` data. `s_axil_wready` depended on the combinational address decode `m_aw_tgt`, which dropped once `awaddr` moved even though the slave was locked. Gating `WREADY` on `wr_locked` and `wr_owner` fixed the stall and reinforced keeping formal checks directly on the crossbar.
- **APB bridge skipped `SETUP` (`BUG-005`):** Directed test `test_br01_single_rw_zero_wait` caught APB writes finishing without `PENABLE` ever pulsing high. `ST_ACCESS` checked `if (m_apb_pready)` on the same cycle `m_apb_penable` was scheduled from `0` to `1`, so a zero-wait slave terminated the transfer early. Requiring `m_apb_penable && m_apb_pready` fixed it and showed why protocol monitors need cycle-accurate pin checks.
- **CDC slow-register pipeline skew and single-domain reset hang (`BUG-013`, `BUG-024`):** The `pyuvm` scoreboard caught `slow_regs` returning data from the previous address because request fields latched on `req_pop` (one cycle late), and review of `CD-03` found `axil_cdc_bridge` could hang in `ST_WAIT_RESP` if `rst_slow_n` asserted alone. Latching at `ST_IDLE` entry and adding cross-domain synchronized FIFO flush with `SLVERR` abort resolved both.
- **Testbench blind spots caught by mutation (`BUG-020`, `BUG-021`):** Two surviving mutants exposed tests that could pass on broken RTL: the bridge test compared readback against `apb_slave.memory` (which had captured the corrupted `pwdata`) instead of golden stimulus, and the RAM test only exercised 2 of 256 words. Checking against golden vectors and sweeping all 256 words killed both mutants.

## Limitations and Unimplemented Features

- **Bounded formal suites (5 of 10):** `axil_cdc_bridge` (`BMC 30`) and `async_fifo` (`BMC 25`) use `multiclock` `async2sync`; `axil_xbar` (`BMC 20`), `axil_ram` (`BMC 20`), and `apb_uart` (`BMC 25`) remain bounded (`docs/limitations.md`), and `axil_csr` splits causality checks into `BMC 20` (`DEC-006`).
- **Simulation models & standalone blocks:** Slave/peripheral responders are `cocotb` Python models (`DEC-005`), `rr_arbiter.v` is a standalone library block (`axil_xbar.v` uses inline arbiters, `DEC-007`), and `iverilog -Wall` emits benign unpacked-array `@*` warnings in `axil_xbar.v` while Verilator lint is clean (`docs/limitations.md`).
- **Pre-layout timing:** No physical CTS/reset buffering (`rst_sys_n` limits full-netlist `clk_sys` to `34.97 MHz`, `DEC-011`).
- **Not implemented (`docs/spec.md`):** Gate-level netlist simulation (`S-02`), OpenLane GDSII (`S-03`), third RISC-V master (`X-01`), and multi-outstanding AXI4 (`X-02`).

## Quick Start

Requires OSS CAD Suite (`iverilog`, `verilator`, `yosys`, `sby`, `boolector`) and Python packages from [`requirements.txt`](requirements.txt); `make synth` / `make sta` additionally require OpenSTA and SKY130 liberty files.

```bash
source scripts/env.sh
make env-check
make lint
make unit SIM=icarus
make block SIM=icarus
make regress SIM=icarus SEEDS=1
```

See [`docs/HOW_TO_RUN.md`](docs/HOW_TO_RUN.md) for single-test runs, coverage reports, formal proofs, mutation runs, synthesis/STA, and troubleshooting.

## Repository Layout

```text
amba-fabric/
├── .github/workflows/ci.yml   # GitHub Actions workflow
├── .gitignore                 # Ignore build, sim, formal, mutation, and log artifacts
├── LICENSE                    # MIT License
├── Makefile                   # Top-level lint, sim, formal, mutation, synth, and STA targets
├── README.md
├── requirements.txt           # Pinned Python dependencies
├── docs/                      # Spec, interfaces, decisions, vplan, results, bugs, logs
├── formal/                    # 10 SymbiYosys suites (*.sby) and *_props.v checkers
├── mutation/                  # Yosys mutation driver, frozen 240-mutant list, equiv & sanity checks
├── rtl/                       # Verilog-2005 RTL (common/, axil/, apb/, cdc/, amba_fabric_top.v)
├── scripts/                   # Env setup, regression, coverage merge, formal, doc/lint checks
├── synth/                     # Yosys SKY130 script, SDC constraints, OpenSTA & Fmax sweep
└── tb/                        # L0 unit (unit/), L1 block (block/), models/, and L2 pyuvm (pyuvm/)
```

## License

MIT License — see [`LICENSE`](LICENSE).
