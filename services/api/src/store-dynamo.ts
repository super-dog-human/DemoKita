import { ConditionalCheckFailedException, DynamoDBClient, TransactionCanceledException } from "@aws-sdk/client-dynamodb";
import {
  DeleteCommand,
  DynamoDBDocumentClient,
  GetCommand,
  PutCommand,
  QueryCommand,
  TransactWriteCommand,
  UpdateCommand,
} from "@aws-sdk/lib-dynamodb";
import type { Condition, Item, QueryOptions, Store, Write } from "./store.ts";

function conditionParams(condition?: Condition) {
  if (!condition) return {};
  if ("notExists" in condition) return { ConditionExpression: "attribute_not_exists(pk)" };
  return {
    ConditionExpression: "#f < :v",
    ExpressionAttributeNames: { "#f": condition.lessThan.field },
    ExpressionAttributeValues: { ":v": condition.lessThan.value },
  };
}

export class DynamoStore implements Store {
  private db = DynamoDBDocumentClient.from(new DynamoDBClient({}), {
    marshallOptions: { removeUndefinedValues: true },
  });
  private table: string;

  constructor(table: string) {
    this.table = table;
  }

  // TTL による削除は遅れることがあるので、読み取り側でも期限を確かめる
  private live = (item: Record<string, unknown> | undefined) =>
    item && (item.expiresAt === undefined || (item.expiresAt as number) * 1000 > Date.now()) ? item : undefined;

  async get<T extends Item>(pk: string, sk: string) {
    const out = await this.db.send(new GetCommand({ TableName: this.table, Key: { pk, sk }, ConsistentRead: true }));
    return this.live(out.Item) as T | undefined;
  }

  async put(item: Item, condition?: Condition) {
    try {
      await this.db.send(new PutCommand({ TableName: this.table, Item: item, ...conditionParams(condition) }));
      return true;
    } catch (e) {
      if (e instanceof ConditionalCheckFailedException) return false;
      throw e;
    }
  }

  async transact(writes: Write[]) {
    try {
      await this.db.send(
        new TransactWriteCommand({
          TransactItems: writes.map((w) => ({
            Put: { TableName: this.table, Item: w.item, ...conditionParams(w.condition) },
          })),
        }),
      );
      return true;
    } catch (e) {
      if (
        e instanceof TransactionCanceledException &&
        e.CancellationReasons?.some((r) => r.Code === "ConditionalCheckFailed")
      ) {
        return false;
      }
      throw e;
    }
  }

  async delete(pk: string, sk: string) {
    await this.db.send(new DeleteCommand({ TableName: this.table, Key: { pk, sk } }));
  }

  async take<T extends Item>(pk: string, sk: string) {
    const out = await this.db.send(
      new DeleteCommand({ TableName: this.table, Key: { pk, sk }, ReturnValues: "ALL_OLD" }),
    );
    return this.live(out.Attributes) as T | undefined;
  }

  async query<T extends Item>(pk: string, options: QueryOptions = {}) {
    const { prefix, between, reverse, limit } = options;
    const values: Record<string, unknown> = { ":pk": pk };
    let expression = "pk = :pk";
    if (between) {
      expression += " AND sk BETWEEN :a AND :b";
      [values[":a"], values[":b"]] = between;
    } else if (prefix) {
      expression += " AND begins_with(sk, :p)";
      values[":p"] = prefix;
    }
    const items: T[] = [];
    let start: Record<string, unknown> | undefined;
    do {
      const out = await this.db.send(
        new QueryCommand({
          TableName: this.table,
          KeyConditionExpression: expression,
          ExpressionAttributeValues: values,
          ScanIndexForward: !reverse,
          ExclusiveStartKey: start,
          Limit: limit ? limit - items.length : undefined,
        }),
      );
      items.push(...((out.Items ?? []).filter((i) => this.live(i)) as T[]));
      start = out.LastEvaluatedKey;
    } while (start && (!limit || items.length < limit));
    return items;
  }

  async increment(pk: string, sk: string, field: string, by = 1, expiresAt?: number) {
    await this.db.send(
      new UpdateCommand({
        TableName: this.table,
        Key: { pk, sk },
        UpdateExpression: "ADD #f :by" + (expiresAt === undefined ? "" : " SET expiresAt = :e"),
        ExpressionAttributeNames: { "#f": field },
        ExpressionAttributeValues: { ":by": by, ...(expiresAt !== undefined && { ":e": expiresAt }) },
      }),
    );
  }
}
