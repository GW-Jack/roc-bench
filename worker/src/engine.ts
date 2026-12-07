/// Pure-Roc manifold engine WASM runner for Cloudflare Workers.
/// Instantiates the precompiled `engine.wasm` module cleanly per call so
/// linear memory is reclaimed automatically with zero cross-request leaks.

const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder();

export interface EngineResult {
  output: string;
  exitCode: number;
}

interface EngineExports extends WebAssembly.Exports {
  memory: WebAssembly.Memory;
  wasm_alloc_input(len: number): number;
  wasm_run(ptr: number, len: number): number;
  wasm_result_len(): number;
}

export function runWasmEngine(wasmModule: WebAssembly.Module, payload: string): EngineResult {
  let memory: WebAssembly.Memory | null = null;
  const instance = new WebAssembly.Instance(wasmModule, {
    env: {
      host_panic(ptr: number, len: number): never {
        const msg = memory
          ? textDecoder.decode(new Uint8Array(memory.buffer, ptr, len))
          : "unknown panic";
        throw new Error(`Roc WASM engine panic: ${msg}`);
      },
      host_dbg(ptr: number, len: number): void {
        if (memory) {
          console.log("[roc-bench-engine]", textDecoder.decode(new Uint8Array(memory.buffer, ptr, len)));
        }
      },
    },
  });

  const exports = instance.exports as EngineExports;
  memory = exports.memory;

  const encoded = textEncoder.encode(payload);
  const inPtr = exports.wasm_alloc_input(encoded.length);
  new Uint8Array(memory.buffer, inPtr, encoded.length).set(encoded);

  const outPtr = exports.wasm_run(inPtr, encoded.length);
  const outLen = exports.wasm_result_len();
  const raw = textDecoder.decode(new Uint8Array(memory.buffer, outPtr, outLen));

  const lines = raw.split("\n");
  const cleanLines: string[] = [];
  let exitCode = 0;

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].replace(/\r$/, "");
    if (line.startsWith("__EXIT__:")) {
      const parsed = Number.parseInt(line.slice("__EXIT__:".length), 10);
      if (!Number.isNaN(parsed)) exitCode = parsed;
    } else {
      if (line.length === 0 && i === lines.length - 1) continue;
      cleanLines.push(line);
    }
  }

  return {
    output: cleanLines.length > 0 ? `${cleanLines.join("\n")}\n` : "",
    exitCode,
  };
}
