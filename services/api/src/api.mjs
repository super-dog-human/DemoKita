// 雛形: 実装までは 501 を返す
export const handler = async () => ({
  statusCode: 501,
  headers: { "content-type": "application/json" },
  body: JSON.stringify({ message: "not implemented" }),
});
