// Lambda ごとに 1 ファイルへまとめる。AWS SDK はランタイム同梱のものを使う
import { build } from "esbuild";
import { rm } from "node:fs/promises";

await rm("dist", { recursive: true, force: true });
for (const [name, entry] of [["api", "src/lambda-api.ts"], ["aggregator", "src/lambda-aggregator.ts"]]) {
  await build({
    entryPoints: [entry],
    outfile: `dist/${name}/index.mjs`,
    bundle: true,
    platform: "node",
    target: "node22",
    format: "esm",
    external: ["@aws-sdk/*"],
    banner: { js: "import { createRequire } from 'node:module'; const require = createRequire(import.meta.url);" },
  });
}
