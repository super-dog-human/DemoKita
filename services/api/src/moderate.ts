// 使い方:
//   GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run moderate -- restrict <demoId> <messageId>
//   GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run moderate -- release <accountId>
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
} else {
  console.error("restrict <demoId> <messageId> か release <accountId> を指定してください");
  process.exit(1);
}
