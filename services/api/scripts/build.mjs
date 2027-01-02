// Cloud Run functions に渡すソースを dist に作る。api と aggregator は同じソースで、入口だけが違う。
// ライブラリはまとめず、Cloud Build で同じバージョンを入れる
import { build } from "esbuild";
import { cp, readFile, rm, writeFile } from "node:fs/promises";

await rm("dist", { recursive: true, force: true });
await build({
  entryPoints: ["src/gcp.ts"],
  outfile: "dist/index.mjs",
  bundle: true,
  platform: "node",
  target: "node24",
  format: "esm",
  packages: "external",
});

await cp("../../apps/web/public", "dist/web", { recursive: true });

const { dependencies } = JSON.parse(await readFile("package.json", "utf8"));
const exact = {};
for (const name of Object.keys(dependencies)) {
  exact[name] = JSON.parse(await readFile(`node_modules/${name}/package.json`, "utf8")).version;
}
// functions-framework はクラウド側でだけ使う
exact["@google-cloud/functions-framework"] = "^4.0.0";
await writeFile("dist/package.json", JSON.stringify({ name: "demokita-api", private: true, type: "module", main: "index.mjs", dependencies: exact }, null, 2) + "\n");
