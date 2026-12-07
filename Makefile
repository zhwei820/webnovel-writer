EMBED_HF    ?= Qwen/Qwen3-Embedding-0.6B-GGUF:Q8_0
RERANK_HF   ?= gpustack/bge-reranker-v2-m3-GGUF:Q8_0
EMBED_PORT  ?= 8081
RERANK_PORT ?= 8082
RAG_STATE   ?= $(HOME)/.local/state/webnovel-llama
GLOBAL_ENV  := $(HOME)/.claude/webnovel-writer/.env

.PHONY: rag-up rag-down rag-restart rag-status rag-logs rag-env

# 本地 embedding / rerank 服务（llama.cpp），依赖 `brew install llama.cpp`
rag-up:
	@mkdir -p $(RAG_STATE)
	@if curl -sf 127.0.0.1:$(EMBED_PORT)/health >/dev/null; then echo "embed already up :$(EMBED_PORT)"; else \
		nohup llama-server -hf $(EMBED_HF) --embedding --pooling last -c 8192 -ub 8192 \
			--host 127.0.0.1 --port $(EMBED_PORT) > $(RAG_STATE)/embed.log 2>&1 & echo $$! > $(RAG_STATE)/embed.pid; fi
	@if curl -sf 127.0.0.1:$(RERANK_PORT)/health >/dev/null; then echo "rerank already up :$(RERANK_PORT)"; else \
		nohup llama-server -hf $(RERANK_HF) --reranking -c 8192 -ub 8192 \
			--host 127.0.0.1 --port $(RERANK_PORT) > $(RAG_STATE)/rerank.log 2>&1 & echo $$! > $(RAG_STATE)/rerank.pid; fi
	@for i in $$(seq 1 60); do \
		curl -sf 127.0.0.1:$(EMBED_PORT)/health >/dev/null && curl -sf 127.0.0.1:$(RERANK_PORT)/health >/dev/null && break; sleep 2; done
	@$(MAKE) --no-print-directory rag-status

rag-down:
	@for s in embed rerank; do \
		if [ -f $(RAG_STATE)/$$s.pid ]; then kill $$(cat $(RAG_STATE)/$$s.pid) 2>/dev/null && echo "stopped $$s"; rm -f $(RAG_STATE)/$$s.pid; fi; done
	@pkill -f "llama-server .*--port ($(EMBED_PORT)|$(RERANK_PORT))" 2>/dev/null || true

rag-restart: rag-down rag-up

rag-status:
	@curl -sf 127.0.0.1:$(EMBED_PORT)/health >/dev/null && echo "embed  :$(EMBED_PORT) up" || echo "embed  :$(EMBED_PORT) DOWN"
	@curl -sf 127.0.0.1:$(RERANK_PORT)/health >/dev/null && echo "rerank :$(RERANK_PORT) up" || echo "rerank :$(RERANK_PORT) DOWN"

rag-logs:
	@tail -n 20 $(RAG_STATE)/embed.log $(RAG_STATE)/rerank.log

# 写全局 .env（项目根下的 .env 优先于它）；已存在则不覆盖
rag-env:
	@if [ -f $(GLOBAL_ENV) ]; then echo "$(GLOBAL_ENV) exists, skip"; else \
		mkdir -p $(dir $(GLOBAL_ENV)) && printf '%s\n' \
		"EMBED_BASE_URL=http://127.0.0.1:$(EMBED_PORT)/v1" "EMBED_MODEL=Qwen3-Embedding-0.6B" "EMBED_API_KEY=local" \
		"RERANK_BASE_URL=http://127.0.0.1:$(RERANK_PORT)/v1" "RERANK_MODEL=bge-reranker-v2-m3" "RERANK_API_KEY=local" \
		> $(GLOBAL_ENV) && echo "wrote $(GLOBAL_ENV)"; fi
