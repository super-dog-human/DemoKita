// 使い方: TABLE_NAME=democounter-dev npm run import-demos -- demos.json
import { readFileSync } from "node:fs";
import { parseDemos } from "./demo-file.ts";
import { required } from "./lambda-common.ts";
import { saveDemo } from "./model.ts";
import { DynamoStore } from "./store-dynamo.ts";

const store = new DynamoStore(required("TABLE_NAME"));
const demos = parseDemos(readFileSync(process.argv[2], "utf8"));
for (const demo of demos) await saveDemo(store, demo);
console.log(`${demos.length} 件を登録しました`);
