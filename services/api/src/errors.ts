const STATUS = {
  invalid_request: 400,
  invalid_proof: 401,
  recovery_failed: 401,
  not_joined: 403,
  not_found: 404,
  not_event_day: 422,
  outside_area: 422,
  low_accuracy: 422,
  stale_location: 422,
  simulated_location: 422,
  rejected_text: 422,
  upgrade_required: 426,
  rate_limited: 429,
  internal: 500,
} as const;

export type ErrorCode = keyof typeof STATUS;

export class ApiError extends Error {
  readonly code: ErrorCode;
  readonly status: number;

  constructor(code: ErrorCode, message: string = code) {
    super(message);
    this.code = code;
    this.status = STATUS[code];
  }
}
