// 使い方: GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run import-demos -- demos.json
import { readFileSync } from "node:fs";
import { parseDemos } from "./demo-file.ts";
import { saveDemo } from "./model.ts";
import { FirestoreStore } from "./store-firestore.ts";

const store = new FirestoreStore();
const demos = parseDemos(readFileSync(process.argv[2], "utf8"));
for (const demo of demos) await saveDemo(store, demo);
console.log(`${demos.length} 件を登録しました`);
