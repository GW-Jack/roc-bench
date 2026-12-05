window.ROC_BENCH_SNAPSHOT = `
FORMAT|roc-bench-snapshot-v1
MILESTONE|beat-idiomatic-c|Beat Idiomatic C Across the Board|0.709|0.796|1.000|13|19|30|0.080|ok
REGRET|0.065|0.010|3
AXIS|ARM64 Mac Runtime|1.14|0.96|0.89|1.000|1.000
AXIS|x86-64 Linux Runtime|1.19|1.07|1.07|0.635|0.635
AXIS|ARM64 Server Runtime|1.15|0.98|0.90|1.000|1.000
AXIS|Peak Memory / ARC|1.16|1.01|0.92|0.944|1.000
PR|34|CAND-1:GlobalBreakthrough|EXPANSION|1.000|0.096|0.102|-0.050|comp(3+6)|0|none|-0.155|-0.136|-0.160|-0.153|-0.136
PR|35|CAND-2:NicheArmMemBreakthrough|EXPANSION|1.000|0.014|0.087|-0.043|comp(5+6)|0|none|0.014|0.050|-0.243|-0.026|-0.229
PR|36|CAND-3:ManifoldSlide(Tradeoff)|SLIDE|0.000|0.000|0.007|0.002|comp(1+5)|0|none|0.027|0.129|-0.154|-0.118|-0.133
PR|37|CAND-4:DominatedInterior|DOMINATED|0.000|0.000|0.000|0.024|comp(1+3)|0|none|0.110|0.207|-0.095|-0.060|-0.058
PR|38|CAND-5:CanaryRegression|SLIDE|0.219|0.001|0.000|-0.003|comp(2+3)|1|deep_nested_records/runtime +38.1% (z=42.746)|-0.039|-0.034|-0.056|-0.033|-0.030
PR|39|CAND-6:NoOp|NO-OP|0.000|0.000|0.000|0.015|comp(2+5)|0|none|-0.004|0.002|0.000|0.005|0.002
REPO|0|roc-json|alloc-heavy|public|0.97|0.94|0.987|1|0.653|0|none|0.001|0.025|0.269|0.337|0.368
REPO|1|roc-parser|numeric-loop|public|0.98|0.96|0.948|1|0.180|0|none|0.000|0.001|0.350|0.350|0.300
REPO|2|ecs-physics|parser-ast|public|1.00|0.97|0.664|1|0.180|0|none|0.000|0.000|0.353|0.346|0.302
REPO|3|http-router|string-io|public|1.01|0.99|0.166|0|0.180|0|none|0.000|0.000|0.353|0.347|0.300
REPO|4|markdown-ast|large-app|public|1.04|1.01|0.007|0|0.180|0|none|0.029|0.044|0.323|0.348|0.257
REPO|5|bplus-tree|alloc-heavy|public|1.05|1.02|0.002|0|0.180|0|none|0.006|0.011|0.344|0.343|0.297
REPO|6|csv-stream|numeric-loop|public|1.06|1.04|0.000|0|0.180|0|none|0.000|0.000|0.347|0.349|0.304
REPO|7|raytracer|parser-ast|public|0.97|0.95|0.992|1|0.180|0|none|0.007|0.010|0.337|0.355|0.292
REPO|8|sqlite-query|string-io|public|0.98|0.95|0.961|1|0.180|0|none|0.000|0.000|0.364|0.328|0.308
REPO|9|regex-dfa|large-app|public|1.00|0.97|0.670|1|0.180|0|none|0.000|0.000|0.358|0.347|0.295
REPO|10|xml-dom|alloc-heavy|public|1.01|0.97|0.197|0|0.282|0|none|0.027|0.048|0.387|0.215|0.322
REPO|11|graph-dijkstra|numeric-loop|public|1.03|1.01|0.014|0|0.180|0|none|0.009|0.006|0.337|0.367|0.281
REPO|12|tar-zstd|parser-ast|public|1.05|1.02|0.001|0|0.180|0|none|0.021|0.041|0.322|0.333|0.282
REPO|13|chess-perft|string-io|public|1.07|1.05|0.000|0|0.180|0|none|0.025|0.033|0.307|0.367|0.269
REPO|14|log-aggregator|large-app|public|0.97|0.95|0.985|1|0.180|0|none|0.022|0.042|0.315|0.347|0.274
REPO|15|diff-myers|alloc-heavy|public|0.98|0.95|0.938|1|0.180|0|none|0.004|0.021|0.348|0.326|0.301
REPO|16|wasm-interp|numeric-loop|public|1.00|0.97|0.647|1|0.180|0|none|0.002|0.006|0.358|0.344|0.291
REPO|17|deep_nested_records|parser-ast|public|1.01|0.98|0.321|0|0.885|1|caught +38.1% on PR#38 (z=42.746)|0.061|0.000|0.429|0.287|0.222
REPO|18|cbor-codec|string-io|public|1.04|1.02|0.002|0|0.361|0|none|0.048|0.081|0.280|0.354|0.237
REPO|19|fft-audio|large-app|public|1.06|1.03|0.000|0|0.180|0|none|0.048|0.112|0.312|0.300|0.228
REPO|20|template-html|alloc-heavy|public|1.07|1.04|0.000|0|0.180|0|none|0.020|0.051|0.325|0.326|0.278
REPO|21|semver-solver|numeric-loop|public|0.96|0.94|0.994|1|0.180|0|none|0.003|0.006|0.352|0.342|0.296
REPO|22|roc-fmt-large|parser-ast|public|0.98|0.95|0.955|1|0.180|0|none|0.000|0.000|0.362|0.342|0.297
REPO|23|kv-lsm-store|string-io|public|1.00|0.98|0.415|0|0.180|0|none|0.023|0.034|0.316|0.361|0.266
REPO|24|static-site-gen|large-app|public|1.02|0.99|0.088|0|0.180|0|none|0.010|0.033|0.332|0.338|0.287
REPO|25|typecheck-stress|alloc-heavy|public|1.03|0.99|0.016|0|0.180|0|none|0.013|0.031|0.357|0.278|0.322
REPO|26|private-fintech-#1|numeric-loop|private|1.04|1.02|0.002|0|0.180|0|none|0.000|0.000|0.358|0.346|0.296
REPO|27|private-telemetry-#2|parser-ast|private|1.06|1.04|0.000|0|0.180|0|none|0.000|0.000|0.354|0.347|0.298
REPO|28|private-compiler-#3|string-io|private|0.97|0.95|0.986|1|0.180|0|none|0.022|0.034|0.318|0.352|0.274
REPO|29|private-trading-#4|large-app|private|0.98|0.95|0.949|1|0.223|0|none|0.000|0.007|0.352|0.336|0.305
WORKER|0|jack-m5-max|arm64-macos|0.018|A|91|37.383
WORKER|1|alice-m3-pro|arm64-macos|0.042|C|33|3.701
WORKER|2|dev-macbook-air|arm64-macos|0.050|D|90|7.402
WORKER|3|hetzner-cpx51-x86|x86_64-linux|0.014|A|32|16.996
WORKER|4|ryzen-9950x-box|x86_64-linux|0.018|A|90|37.539
WORKER|5|thinkpad-x1-linux|x86_64-linux|0.043|C|32|3.431
WORKER|6|aws-graviton4-ref|arm64-linux|0.015|A|91|45.593
WORKER|7|rpi5-volunteer|arm64-linux|0.036|C|31|4.616
PROFILE|21|comp(5+6)
PROFILE|15|comp(2+6)
PROFILE|23|comp(1+4+5)
`;
