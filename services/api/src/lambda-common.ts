import { PublishCommand, SNSClient } from "@aws-sdk/client-sns";
import type { Context } from "./context.ts";
import { S3Objects } from "./objects-s3.ts";
import { DynamoStore } from "./store-dynamo.ts";

export function required(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`環境変数 ${name} がありません`);
  return value;
}

export function baseContext(): Omit<Context, "verifiers" | "devices" | "tokenSecret"> {
  const sns = new SNSClient({});
  return {
    store: new DynamoStore(required("TABLE_NAME")),
    logs: new S3Objects(required("LOG_BUCKET")),
    heatmap: new S3Objects(required("HEATMAP_BUCKET")),
    now: Date.now,
    minAppVersion: process.env.MIN_APP_VERSION,
    notify: async (subject, message) => {
      await sns.send(new PublishCommand({ TopicArn: required("REPORT_TOPIC_ARN"), Subject: "DemoCounter report", Message: `${subject}\n\n${message}` }));
    },
  };
}
