#!/bin/sh
# Inkling-2-Mini (26B total, 3.4B active) with vision at the full 262,144-token context, on this PS5 alone:
# the choice when you need images (Qwen4 in run-llama.sh is text only). Fetch it with MODEL=inkling
# fetch-models.sh, copy this file over $BIN_DIR/run-llama.sh and restart llama-server.
# llama-server is the API: OpenAI-compatible on :1234, with images, tool calls and its web UI.
# The dashboard reads the flags below from this file, so keep the model paths literal. If the build or the
# models live elsewhere (another drive), edit the paths here.
#  -c 262144 -ctk/-ctv q4_0   the whole context; q8_0 would need ~2 GB more than the console has
#  -ub 512                    with vision at 262K this leaves ~1 GB free after loading. -ub 256 frees
#                             ~850 MB more and reads long prompts somewhat slower
#  --cache-ram 0, --ctx-checkpoints 1   the prompt cache and checkpoints live in host RAM, the scarce part
#  --spec-type ngram-mod      drafts tokens from text already in the conversation and has the model check
#                             them in one batch. The model still decides every token; edits that repeat code back run ~1.7x
#                             faster (59 vs 35 tok/s on a whole-file rename), new text runs at normal speed.
#                             Costs no extra memory
#  no API key                 anyone on the LAN can use it
#  sampling                   temperature 1 (the model's generation_config), no top-k/top-p/min-p truncation
# Clients set reasoning per request: "chat_template_kwargs": {"reasoning_effort": "low|medium|high"}.
# Paths come from /etc/default/ps5-llama (template: system/ps5-llama.env); the fallbacks below keep
# today's layout when it's absent.
[ -r /etc/default/ps5-llama ] && . /etc/default/ps5-llama
: "${LLAMACPP_DIR:=/var/lib/ps5-llama/lamacpp}"
: "${MODELS_DIR:=/var/lib/ps5-llama/models}"
: "${BIN_DIR:=/opt/ps5-llama/bin}"
cd "$LLAMACPP_DIR"
LD_LIBRARY_PATH="$LLAMACPP_DIR/build/bin"
export LD_LIBRARY_PATH
# Cap llama.cpp's f16 K/V scratch for flash attention (patches/01). Uncapped it grows by 4 KiB per
# context token and never shrinks. Up to ~32K of context prompt reads keep the faster path.
GGML_VK_FA_DEQUANT_KV_MAX_MB=128
export GGML_VK_FA_DEQUANT_KV_MAX_MB
exec ./build/bin/llama-server \
  -m "$MODELS_DIR/Inkling-2-Mini-UD-IQ2_XXS.gguf" --alias inkling-2-mini \
  --mmproj "$MODELS_DIR/Inkling-2-Mini-mmproj-F16.gguf" \
  -ngl 99 \
  -np 1 -fa on -c 262144 -ctk q4_0 -ctv q4_0 -b 1024 -ub 512 --cache-ram 0 --ctx-checkpoints 1 \
  --jinja --spec-type ngram-mod \
  --host 0.0.0.0 --port 1234 \
  --temp 1 --top-k 0 --top-p 1 --min-p 0
