#!/bin/sh
# Qwen4-35B-A3B (35B total, 3B active) at unsloth's UD-IQ2_XXS, text only, at the full 262,144-token
# context, on this PS5 alone. llama-server is the API: OpenAI-compatible on :1234, with tool calls and its
# web UI. The dashboard reads the flags below from this file, so keep the model path literal.
# The model is two files: give -m the first, llama.cpp finds the second beside it.
#  GGML_VK_ALLOW_SYSMEM_FALLBACK=1, -ngl 99 -fit off
#                             every layer on the GPU. The weights don't fit the 8 GiB carve-out, so they
#                             spill into GTT (system RAM the GPU maps) and the GPU still does all the math.
#                             Experts on the CPU instead run ~5x slower
#  -lm mmap -lzm on           the second file is one 11 GB per-layer embedding table; mmap it and read
#                             rows from disk as they're needed (the PS5's Vulkan device reports no mmap,
#                             so llama.cpp's default turns this off)
#  -c 262144 -ctk/-ctv q4_0   the whole context; q8_0 K/V runs out of memory at 256K
#  -ub 256                    required for long prompts. Its smaller compute buffers leave ~300 MB more RAM.
#                             With -ub 512 the console ran out of memory 45K-123K tokens into a 245K prompt:
#                             VRAM fills as the context grows, the driver then moves buffers out to RAM, and
#                             the kernel kills llama-server. At 256, VRAM still had ~45 MB to spare at 217K
#  --cache-ram 0              the prompt cache lives in host RAM, the scarce part
#  --ctx-checkpoints 1        Qwen4 is partly recurrent and checkpoints its state in RAM; the default
#                             count of checkpoints ran the console out of memory
#  no API key                 anyone on the LAN can use it
#  sampling                   Qwen's recommended temperature 1.0, top-p 0.95, top-k 20, min-p 0
# Clients turn thinking off per request with "chat_template_kwargs": {"enable_thinking": false}.
# Paths come from /etc/default/ps5-llama (template: system/ps5-llama.env); the fallbacks below keep
# today's layout when it's absent.
[ -r /etc/default/ps5-llama ] && . /etc/default/ps5-llama
: "${LLAMACPP_DIR:=/var/lib/ps5-llama/lamacpp}"
: "${MODELS_DIR:=/var/lib/ps5-llama/models}"
cd "$LLAMACPP_DIR"
LD_LIBRARY_PATH="$LLAMACPP_DIR/build/bin"
export LD_LIBRARY_PATH
GGML_VK_ALLOW_SYSMEM_FALLBACK=1
# Cap llama.cpp's f16 K/V scratch for flash attention (patches/01). Uncapped it grows with the context
# and never shrinks. Up to ~32K of context prompt reads keep the faster path.
GGML_VK_FA_DEQUANT_KV_MAX_MB=128
export GGML_VK_ALLOW_SYSMEM_FALLBACK GGML_VK_FA_DEQUANT_KV_MAX_MB
# mtp 2 with a reduce context to ~200K is a good trade-off for better decoding performance (+10 tok/s in code generation) and still offer quite bit of context space
exec ./build/bin/llama-server \
  -m "$MODELS_DIR/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf" --alias qwen4 \
  -ngl 99 -fit off -lm mmap -lzm on \
  -np 1 -fa on -c 200000 -ctk q4_0 -ctv q4_0 -ub 256 --cache-ram 0 --ctx-checkpoints 1 \
  --jinja \
  --host 0.0.0.0 --port 1234 \
  --temp 1.0 --top-p 0.95 --top-k 20 --min-p 0 \
  --spec-type draft-mtp \
  --spec-draft-n-max 2
