"""Offline batch inference with vLLM (run with the vLLM environment's Python; imports nothing from livescope_ml).
Input JSONL rows: {id, images: [paths], prompt, max_tokens}; output JSONL rows: {id, text}."""
import argparse
import json
import time

from PIL import Image
from vllm import LLM, SamplingParams


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", required=True)
    parser.add_argument("--requests", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--max-model-len", type=int, default=8192)
    parser.add_argument("--gpu-memory-utilization", type=float, default=0.90)
    parser.add_argument("--limit", type=int, default=None, help="only the first N requests (throughput probe)")
    args = parser.parse_args()

    rows = [json.loads(line) for line in open(args.requests)]
    if args.limit:
        rows = rows[: args.limit]
    llm = LLM(model=args.model, max_model_len=args.max_model_len, gpu_memory_utilization=args.gpu_memory_utilization,
              limit_mm_per_prompt={"image": 2}, seed=0)
    conversations, params = [], []
    for row in rows:
        content = [{"type": "image_pil", "image_pil": Image.open(p).convert("RGB")} for p in row["images"]]
        content.append({"type": "text", "text": row["prompt"]})
        conversations.append([{"role": "user", "content": content}])
        params.append(SamplingParams(temperature=0.0, max_tokens=row["max_tokens"]))
    started = time.time()
    outputs = llm.chat(conversations, params, use_tqdm=True)
    elapsed = time.time() - started
    with open(args.out, "w") as f:
        for row, output in zip(rows, outputs):
            f.write(json.dumps({"id": row["id"], "text": output.outputs[0].text}) + "\n")
    print(json.dumps({"requests": len(rows), "seconds": elapsed, "req_per_s": len(rows) / max(elapsed, 1e-9)}))


if __name__ == "__main__":
    main()
