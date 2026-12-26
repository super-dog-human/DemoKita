import { type Bucket, Storage } from "@google-cloud/storage";
import type { ObjectStore } from "./objects.ts";

const status = (e: unknown) => (e as { code?: number }).code;

export class GcsObjects implements ObjectStore {
  private bucket: Bucket;

  constructor(bucket: string) {
    this.bucket = new Storage().bucket(bucket);
  }

  async create(key: string, body: string) {
    try {
      // 世代 0 を指定すると、まだないときだけ書ける
      await this.bucket.file(key).save(body, { resumable: false, preconditionOpts: { ifGenerationMatch: 0 } });
      return true;
    } catch (e) {
      if (status(e) === 412) return false;
      throw e;
    }
  }

  async put(key: string, body: string) {
    await this.bucket.file(key).save(body, { resumable: false });
  }

  async get(key: string) {
    try {
      const [content] = await this.bucket.file(key).download();
      return content.toString("utf8");
    } catch (e) {
      if (status(e) === 404) return undefined;
      throw e;
    }
  }

  async list(prefix: string) {
    const [files] = await this.bucket.getFiles({ prefix });
    return files.map((f) => f.name).sort();
  }
}
