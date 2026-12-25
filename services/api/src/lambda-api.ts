import { GetParameterCommand, SSMClient } from "@aws-sdk/client-ssm";
import type { APIGatewayProxyHandlerV2 } from "aws-lambda";
import { appAttestVerifier } from "./attest/appattest.ts";
import { deviceCheckRegistry } from "./attest/devicecheck.ts";
import type { Context } from "./context.ts";
import { baseContext, required } from "./lambda-common.ts";
import { handle } from "./router.ts";

async function createContext(): Promise<Context> {
  const ssm = new SSMClient({});
  const secret = async (name: string) => {
    const out = await ssm.send(
      new GetParameterCommand({ Name: `${required("SSM_PREFIX")}/${name}`, WithDecryption: true }),
    );
    return out.Parameter!.Value!;
  };
  const environment = required("APPLE_ENVIRONMENT") === "production" ? "production" : "development";
  const teamId = required("APPLE_TEAM_ID");
  return {
    ...baseContext(),
    tokenSecret: await secret("session-token-key"),
    verifiers: [appAttestVerifier({ appId: `${teamId}.${required("APPLE_BUNDLE_ID")}`, environment })],
    devices: deviceCheckRegistry({
      privateKey: await secret("devicecheck-key"),
      keyId: required("DEVICECHECK_KEY_ID"),
      teamId,
      environment,
    }),
  };
}

let context: Promise<Context> | undefined;

export const handler: APIGatewayProxyHandlerV2 = async (event) => {
  context ??= createContext().catch((e) => {
    context = undefined;
    throw e;
  });
  const response = await handle(await context, {
    method: event.requestContext.http.method,
    path: event.rawPath,
    query: event.queryStringParameters ?? {},
    headers: event.headers,
    body: Buffer.from(event.body ?? "", event.isBase64Encoded ? "base64" : "utf8"),
  });
  return {
    statusCode: response.status,
    headers: { "content-type": "application/json" },
    body: response.body === undefined ? "" : JSON.stringify(response.body),
  };
};
