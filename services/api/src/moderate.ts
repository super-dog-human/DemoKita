// 使い方:
//   GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run moderate -- ng-add <単語>...（ng-remove、ng-list も同じ形）
//   GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run moderate -- restrict <demoId> <messageId>
//   GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run moderate -- release <accountId>
import { NG_WORDS, ngWords } from "./filter.ts";
import { authorOf, setRestricted } from "./moderation.ts";
import { FirestoreStore } from "./store-firestore.ts";

const store = new FirestoreStore();
const [command, ...args] = process.argv.slice(2);

if (command === "restrict" && args.length === 2) {
  const accountId = await authorOf(store, args[0], args[1]);
  await setRestricted(store, accountId, true);
  console.log(`制限しました。解除するには: npm run moderate -- release ${accountId}`);
} else if (command === "release" && args.length === 1) {
  await setRestricted(store, args[0], false);
  console.log("解除しました");
} else if ((command === "ng-add" || command === "ng-remove") && args.length > 0) {
  const current = await ngWords(store);
  const words = command === "ng-add" ? [...new Set([...current, ...args])] : current.filter((w) => !args.includes(w));
  await store.put({ ...NG_WORDS, words });
  console.log(`禁止語は ${words.length} 件です`);
} else if (command === "ng-list") {
  console.log((await ngWords(store)).join("\n"));
} else {
  console.error("restrict <demoId> <messageId>、release <accountId>、ng-add、ng-remove、ng-list を指定してください");
  process.exit(1);
}
