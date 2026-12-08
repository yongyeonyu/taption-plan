// GEM1208A01: Gemini가 받는 도구 규격(type 없는 칸·exclusiveMinimum 없음)과 글로 온 설정 값.
import test from "node:test";
import assert from "node:assert/strict";
import { toolList } from "../src/mcp.js";
import { typedCommandValue, isCommand } from "../src/validate.js";

function walk(schema, path, problems) {
  if (!schema || typeof schema !== "object") return;
  if ("exclusiveMinimum" in schema || "exclusiveMaximum" in schema) problems.push(`${path}: exclusive bound`);
  for (const [name, prop] of Object.entries(schema.properties ?? {})) {
    if (prop.type === undefined && prop.enum === undefined && prop.anyOf === undefined) problems.push(`${path}.${name}: no type`);
    walk(prop, `${path}.${name}`, problems);
  }
  if (schema.items) walk(schema.items, `${path}[]`, problems);
}

test("every MCP tool schema has typed fields and no exclusive bounds", () => {
  const problems = [];
  for (const tool of toolList()) walk(tool.inputSchema, tool.name, problems);
  assert.deepEqual(problems, []);
});

test("setting and approval values sent as text become the typed value the app needs", () => {
  const base = { format: "bokki-command", version: 1, id: "gem-1" };
  assert.equal(typedCommandValue({ ...base, action: "setSetting", setting: "weather", value: "false" }).value, false);
  assert.equal(typedCommandValue({ ...base, action: "setSetting", setting: "gpsIntervalSeconds", value: "300" }).value, 300);
  assert.equal(typedCommandValue({ ...base, action: "setSetting", setting: "cat", value: "calico" }).value, "calico");
  assert.equal(typedCommandValue({ ...base, action: "requestApproval", request: "retentionDays", value: "7" }).value, 7);
  assert.equal(typedCommandValue({ ...base, action: "setSetting", setting: "weather", value: true }).value, true);
  assert.ok(isCommand(typedCommandValue({ ...base, action: "setSetting", setting: "annualPay", value: "50000000" })));
  assert.equal(typedCommandValue({ ...base, action: "setSetting", setting: "weather", value: "maybe" }).value, "maybe");
});
