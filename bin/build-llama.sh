#!/bin/sh
# Build llama.cpp (Vulkan) in $LLAMACPP_DIR (or $DIR) with patches/ applied in order:
#   01  ours: GGML_VK_FA_DEQUANT_KV_MAX_MB caps flash attention's f16 K/V scratch (see run-llama.sh).
#   02  upstream Vulkan PRs that aren't merged yet and speed up Qwen4's MoE layers: #33745 fused MoE
#       expert kernels, #33170 topk_moe expert selection, #33287 RMS_NORM+SCALE fusion, #33286 UNARY
#       placement in graph_optimize, #33488 mul_mat_vecq trip count, plus a Vulkan fusion of Qwen4's
#       sigmoid -> scale -> hc_post gate (CUDA has it upstream, #33707). Drop each part once it's merged.
# Stop llama.cpp first (llm-mode off): the build needs its memory, and it replaces the running binary.
# To build beside the running tree instead, set DIR (e.g. DIR=$LLAMACPP_DIR/next) and point the unit's
# WorkingDirectory and run-llama.sh at it afterwards.
# Also builds test-backend-ops; check flash attention on this GPU with:
#   cd "$LLAMACPP_DIR" && LD_LIBRARY_PATH=build/bin build/bin/test-backend-ops -b Vulkan0 -o FLASH_ATTN_EXT
# Paths come from /etc/default/ps5-llama (template: system/ps5-llama.env); the fallbacks below keep
# today's layout when it's absent.
set -e
[ -r /etc/default/ps5-llama ] && . /etc/default/ps5-llama
: "${LOG_DIR:=/var/log/ps5-llama}"
: "${LLAMACPP_DIR:=/var/lib/ps5-llama/lamacpp}"
: "${PS5LLAMA_DIR:=/opt/ps5-llama}"
REPO=${REPO:-https://github.com/ggml-org/llama.cpp}
REF=${REF:-8387d233a5c1024f236c53ce6d9dea8087deb535}   # master, 2026-12-07
DIR=${DIR:-$LLAMACPP_DIR}
JOBS=${JOBS:-4}   # 4 fits beside the ~7 GB of RAM; more can run the console out of memory
mkdir -p "$DIR" "$LOG_DIR"
cd "$DIR"
[ -d .git ] || git init -q
git fetch -q --depth 1 "$REPO" "$REF"
git checkout -q -f --detach FETCH_HEAD
git clean -qfd -e build
# patches/ from the clone: beside this script when run from it, else $PS5LLAMA_DIR/patches
PATCHES=${PATCHES:-$(dirname "$(readlink -f "$0")")/../patches}
[ -d "$PATCHES" ] || PATCHES=$PS5LLAMA_DIR/patches
ls "$PATCHES"/*.patch > /dev/null 2>&1 || { echo "build-llama.sh: no patches in $PATCHES (set PATCHES)"; exit 1; }
for p in "$PATCHES"/*.patch; do
  git apply "$p" && echo "applied $(basename "$p")"
done
cmake -B build -DCMAKE_BUILD_TYPE=Release -DGGML_VULKAN=ON -DGGML_RPC=OFF -DLLAMA_BUILD_TESTS=ON \
  > "$LOG_DIR/build.log" 2>&1
cmake --build build --config Release -j "$JOBS" --target llama-server test-backend-ops \
  >> "$LOG_DIR/build.log" 2>&1
ls -l build/bin/llama-server
