import { aggregate } from "./aggregator.ts";
import { baseContext } from "./lambda-common.ts";

const context = { ...baseContext(), verifiers: [], tokenSecret: "" };

export const handler = async () => aggregate(context);
