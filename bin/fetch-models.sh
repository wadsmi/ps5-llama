#!/bin/sh
# Download a model into $MODELS_DIR, checked against Hugging Face's SHA-256. MODEL picks which:
#   qwen4 (default)   Qwen4-35B-A3B UD-IQ2_XXS (unsloth), text only, 23.4 GB in two files:
#                       ...-00001-of-00002.gguf   11.9 GB  the layers
#                       ...-00002-of-00002.gguf   11.5 GB  the per-layer embedding table, read from disk
#                     On the 32 GB drive that leaves ~1.5 GB free: nothing else fits beside it.
#   inkling           Inkling-2-Mini UD-IQ2_XXS (unsloth, 8.5 GB) + its F16 vision projector (0.6 GB)
#   inkling-iq3s      Inkling-2-Mini GSQ-RCO IQ3_S (ISTA-DASLab, 11.4 GB), text only: the better Inkling
#                     quant, 128K context without vision, 64K with it (add MODEL=inkling for the projector)
# MODELS=/mnt/ext/models fetch-models.sh puts them on another drive; then symlink them into
# $MODELS_DIR, because the run scripts name them there.
# Paths come from /etc/default/ps5-llama (template: system/ps5-llama.env); the fallback below keeps
# today's layout when it's absent.
set -e
[ -r /etc/default/ps5-llama ] && . /etc/default/ps5-llama
: "${MODELS_DIR:=/var/lib/ps5-llama/models}"
MODEL=${MODEL:-qwen4}
D=${MODELS:-$MODELS_DIR}
mkdir -p "$D" && cd "$D"
get() {  # url local-name sha256
  [ -e "$2" ] && return
  wget -c -nv -O "$2.part" "$1"
  echo "$3  $2.part" | sha256sum -c
  mv "$2.part" "$2"
}
case $MODEL in
  qwen4)
    B=https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/UD-IQ2_XXS
    get $B/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf \
      a3279790ac5ed52479275f9d7877f473f98261620541184d51a46d4414e2cc3b
    get $B/Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf \
      419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4 ;;
  inkling)
    B=https://huggingface.co/unsloth/Inkling-2-Mini-GGUF/resolve/main
    # Hugging Face names the file "...gguf_file"
    get $B/Mainline_Support/Inkling-2-Mini-UD-IQ2_XXS.gguf_file Inkling-2-Mini-UD-IQ2_XXS.gguf \
      2f953a44281cf861b19ccfdb2ce65f7648e1e92bda4af3729893604fd907c544
    get $B/mmproj-F16.gguf Inkling-2-Mini-mmproj-F16.gguf \
      3bff75ffeb2d6e0371ba7bd42e30d26a7d98aea681fa44b03b5a20891cfa2c5f ;;
  inkling-iq3s)
    get https://huggingface.co/ISTA-DASLab/Inkling-2-Mini-GSQ-RCO-GGUF/resolve/main/Inkling-2-Mini-GSQ-RCO-IQ3_S.gguf \
      Inkling-2-Mini-GSQ-RCO-IQ3_S.gguf 8a3515374c3cd9b65a1677b17e805bb1e32df8e98756e5f0d2fe1837d62aa4cb ;;
  *) echo "MODEL is qwen4, inkling or inkling-iq3s"; exit 2 ;;
esac
ls -l "$D"/*.gguf
