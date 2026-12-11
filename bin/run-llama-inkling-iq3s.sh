#!/bin/sh
# Inkling-2-Mini at ISTA-DASLab's GSQ-RCO IQ3_S, text only, 131,072 tokens of context, on this PS5 alone. The
# better Inkling quant: it passed every check of a small quality set that UD-IQ2_XXS fails (an ISO-duration
# parser), at the same speed (42.5 vs 43.7 tok/s). With vision it fits at 65,536 only: add
# --mmproj $MODELS_DIR/Inkling-2-Mini-mmproj-F16.gguf and -c 65536 (96K ran the console out of memory).
# Fetch it with MODEL=inkling-iq3s fetch-models.sh, copy this file over $BIN_DIR/run-llama.sh, restart llama-server.
# llama-server is the API: OpenAI-compatible on :1234, with tool calls and its web UI.
# The dashboard reads the flags below from this file, so keep the model paths literal. If the build or the
# models live elsewhere (another drive), edit the paths here.
#  -c 131072 -ctk/-ctv q4_0   the whole context; q8_0 would need ~2 GB more than the console has
#  -ub 512                    ~1 GB free after loading at 128K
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
  -m "$MODELS_DIR/Inkling-2-Mini-GSQ-RCO-IQ3_S.gguf" --alias inkling-2-mini \
  -ngl 99 \
  -np 1 -fa on -c 131072 -ctk q4_0 -ctv q4_0 -b 1024 -ub 512 --cache-ram 0 --ctx-checkpoints 1 \
  --jinja --spec-type ngram-mod \
  --host 0.0.0.0 --port 1234 \
  --temp 1 --top-k 0 --top-p 1 --min-p 0
