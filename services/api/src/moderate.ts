// 使い方:
//   GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run moderate -- restrict <accountId>
//   GOOGLE_CLOUD_PROJECT=<プロジェクトID> npm run moderate -- release <accountId>
import { setRestricted } from "./moderation.ts";
import { FirestoreStore } from "./store-firestore.ts";

const [command, accountId, ...rest] = process.argv.slice(2);

if ((command === "restrict" || command === "release") && accountId && rest.length === 0) {
  await setRestricted(new FirestoreStore(), accountId, command === "restrict");
  console.log(command === "restrict" ? `制限しました。解除するには: npm run moderate -- release ${accountId}` : "解除しました");
} else {
  console.error("restrict <accountId> か release <accountId> を指定してください");
  process.exit(1);
}
